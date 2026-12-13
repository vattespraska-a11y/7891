// Copyright (c) Shanhe Studio. All Rights Reserved.

#include "ShanheSaveSubsystem.h"
#include "Dom/JsonObject.h"
#include "HAL/FileManager.h"
#include "Misc/DateTime.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"
#include "Serialization/JsonWriter.h"

FString UShanheSaveSubsystem::SanitizeSlotName(const FString& SlotName)
{
	FString Clean;
	Clean.Reserve(SlotName.Len());
	for (const TCHAR Ch : SlotName)
	{
		if (FChar::IsAlnum(Ch) || Ch == TEXT('_') || Ch == TEXT('-'))
		{
			Clean.AppendChar(Ch);
		}
	}
	return Clean.IsEmpty() ? TEXT("slot_0") : Clean;
}

FString UShanheSaveSubsystem::GetSlotFilePath(const FString& SlotName)
{
	const FString SafeName = SanitizeSlotName(SlotName);
	return FPaths::Combine(FPaths::ProjectSavedDir(), TEXT("ShanheSaves"), SafeName + TEXT(".json"));
}

bool UShanheSaveSubsystem::SerializeSnapshotToJson(const FShanheSaveSnapshot& Snapshot, FString& OutJson)
{
	TSharedRef<FJsonObject> Root = MakeShared<FJsonObject>();
	Root->SetNumberField(TEXT("version"), Snapshot.Version > 0 ? Snapshot.Version : CurrentSaveVersion);
	Root->SetStringField(TEXT("mapName"), Snapshot.MapName);

	TArray<TSharedPtr<FJsonValue>> PosArr;
	PosArr.Add(MakeShared<FJsonValueNumber>(Snapshot.PlayerLocationCm.X));
	PosArr.Add(MakeShared<FJsonValueNumber>(Snapshot.PlayerLocationCm.Y));
	PosArr.Add(MakeShared<FJsonValueNumber>(Snapshot.PlayerLocationCm.Z));
	Root->SetArrayField(TEXT("playerLocationCm"), PosArr);
	Root->SetNumberField(TEXT("playerYawDeg"), Snapshot.PlayerYawDeg);

	Root->SetNumberField(TEXT("level"), Snapshot.Level);
	Root->SetNumberField(TEXT("cultivation"), Snapshot.Cultivation);
	Root->SetNumberField(TEXT("hp"), Snapshot.Hp);
	Root->SetNumberField(TEXT("maxHp"), Snapshot.MaxHp);
	Root->SetNumberField(TEXT("qi"), Snapshot.Qi);
	Root->SetNumberField(TEXT("maxQi"), Snapshot.MaxQi);
	Root->SetNumberField(TEXT("gold"), Snapshot.Gold);
	Root->SetNumberField(TEXT("reputation"), Snapshot.Reputation);
	Root->SetNumberField(TEXT("worldSeed"), Snapshot.WorldSeed);

	const FString Timestamp = Snapshot.SavedAtIsoUtc.IsEmpty()
		? FDateTime::UtcNow().ToIso8601()
		: Snapshot.SavedAtIsoUtc;
	Root->SetStringField(TEXT("savedAtIsoUtc"), Timestamp);

	TSharedRef<FJsonObject> QuestsObj = MakeShared<FJsonObject>();
	for (const TPair<FString, FString>& Pair : Snapshot.QuestStates)
	{
		QuestsObj->SetStringField(Pair.Key, Pair.Value);
	}
	Root->SetObjectField(TEXT("questStates"), QuestsObj);

	TSharedRef<FJsonObject> FlagsObj = MakeShared<FJsonObject>();
	for (const TPair<FString, bool>& Pair : Snapshot.Flags)
	{
		FlagsObj->SetBoolField(Pair.Key, Pair.Value);
	}
	Root->SetObjectField(TEXT("flags"), FlagsObj);

	TSharedRef<FJsonObject> InvObj = MakeShared<FJsonObject>();
	for (const TPair<FString, int32>& Pair : Snapshot.Inventory)
	{
		InvObj->SetNumberField(Pair.Key, Pair.Value);
	}
	Root->SetObjectField(TEXT("inventory"), InvObj);

	TSharedRef<FJsonObject> TalksObj = MakeShared<FJsonObject>();
	for (const TPair<FString, int32>& Pair : Snapshot.NpcTalkCounts)
	{
		TalksObj->SetNumberField(Pair.Key, Pair.Value);
	}
	Root->SetObjectField(TEXT("npcTalkCounts"), TalksObj);

	// 64 位时间戳以字符串保存，避免 JSON 双精度浮点精度损失
	TSharedRef<FJsonObject> CooldownObj = MakeShared<FJsonObject>();
	for (const TPair<FString, int64>& Pair : Snapshot.EncounterCooldownUntilUnix)
	{
		CooldownObj->SetStringField(Pair.Key, LexToString(Pair.Value));
	}
	Root->SetObjectField(TEXT("encounterCooldownUntilUnix"), CooldownObj);

	TSharedRef<TJsonWriter<>> Writer = TJsonWriterFactory<>::Create(&OutJson);
	return FJsonSerializer::Serialize(Root, Writer);
}

bool UShanheSaveSubsystem::MigrateJsonObject(TSharedPtr<FJsonObject> RootObj, int32& InOutVersion, FString& OutError)
{
	if (!RootObj.IsValid())
	{
		OutError = TEXT("Null JSON object during save migration");
		return false;
	}
	// 后续升级到 v2+ 时按版本逐步迁移，保留每一代迁移步骤
	while (InOutVersion < CurrentSaveVersion)
	{
		++InOutVersion;
		RootObj->SetNumberField(TEXT("version"), InOutVersion);
	}
	return true;
}

bool UShanheSaveSubsystem::DeserializeAndValidateJson(
	const FString& InJson,
	FShanheSaveSnapshot& OutSnapshot,
	bool& bOutNewerVersion,
	FString& OutError)
{
	bOutNewerVersion = false;
	if (InJson.IsEmpty())
	{
		OutError = TEXT("Save file is empty");
		return false;
	}

	TSharedPtr<FJsonObject> Root;
	TSharedRef<TJsonReader<>> Reader = TJsonReaderFactory<>::Create(InJson);
	if (!FJsonSerializer::Deserialize(Reader, Root) || !Root.IsValid())
	{
		OutError = TEXT("Failed to parse save JSON");
		return false;
	}

	double RawVersion = 0.0;
	if (!Root->TryGetNumberField(TEXT("version"), RawVersion))
	{
		OutError = TEXT("Save JSON missing required integer field: version");
		return false;
	}
	int32 Version = FMath::RoundToInt(RawVersion);
	if (Version < 1)
	{
		OutError = FString::Printf(TEXT("Invalid save version: %d"), Version);
		return false;
	}
	if (Version > CurrentSaveVersion)
	{
		bOutNewerVersion = true;
		OutError = FString::Printf(
			TEXT("Save version %d is newer than supported version %d"),
			Version,
			CurrentSaveVersion);
		return false;
	}

	if (!MigrateJsonObject(Root, Version, OutError))
	{
		return false;
	}

	FString MapName;
	if (!Root->TryGetStringField(TEXT("mapName"), MapName) || MapName.IsEmpty())
	{
		OutError = TEXT("Save JSON missing required field: mapName");
		return false;
	}

	FShanheSaveSnapshot Parsed;
	Parsed.Version = Version;
	Parsed.MapName = MapName;

	const TArray<TSharedPtr<FJsonValue>>* PosArr = nullptr;
	if (Root->TryGetArrayField(TEXT("playerLocationCm"), PosArr) && PosArr->Num() == 3)
	{
		const double X = (*PosArr)[0]->AsNumber();
		const double Y = (*PosArr)[1]->AsNumber();
		const double Z = (*PosArr)[2]->AsNumber();
		if (!FMath::IsFinite(X) || !FMath::IsFinite(Y) || !FMath::IsFinite(Z))
		{
			OutError = TEXT("Save JSON contains non-finite player location");
			return false;
		}
		Parsed.PlayerLocationCm = FVector(X, Y, Z);
	}

	double TmpNum = 0.0;
	if (Root->TryGetNumberField(TEXT("playerYawDeg"), TmpNum)) Parsed.PlayerYawDeg = static_cast<float>(TmpNum);
	if (Root->TryGetNumberField(TEXT("level"), TmpNum)) Parsed.Level = FMath::Max(1, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("cultivation"), TmpNum)) Parsed.Cultivation = FMath::Max(0, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("hp"), TmpNum)) Parsed.Hp = FMath::Max(0, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("maxHp"), TmpNum)) Parsed.MaxHp = FMath::Max(1, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("qi"), TmpNum)) Parsed.Qi = FMath::Max(0, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("maxQi"), TmpNum)) Parsed.MaxQi = FMath::Max(0, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("gold"), TmpNum)) Parsed.Gold = FMath::Max(0, FMath::RoundToInt(TmpNum));
	if (Root->TryGetNumberField(TEXT("reputation"), TmpNum)) Parsed.Reputation = FMath::RoundToInt(TmpNum);
	if (Root->TryGetNumberField(TEXT("worldSeed"), TmpNum)) Parsed.WorldSeed = FMath::RoundToInt(TmpNum);
	Root->TryGetStringField(TEXT("savedAtIsoUtc"), Parsed.SavedAtIsoUtc);

	const TSharedPtr<FJsonObject>* SubObj = nullptr;
	if (Root->TryGetObjectField(TEXT("questStates"), SubObj) && SubObj->IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : (*SubObj)->Values)
		{
			FString Val;
			if (Pair.Value.IsValid() && Pair.Value->TryGetString(Val))
			{
				Parsed.QuestStates.Add(Pair.Key, Val);
			}
		}
	}
	if (Root->TryGetObjectField(TEXT("flags"), SubObj) && SubObj->IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : (*SubObj)->Values)
		{
			bool bVal = false;
			if (Pair.Value.IsValid() && Pair.Value->TryGetBool(bVal))
			{
				Parsed.Flags.Add(Pair.Key, bVal);
			}
		}
	}
	if (Root->TryGetObjectField(TEXT("inventory"), SubObj) && SubObj->IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : (*SubObj)->Values)
		{
			double Count = 0.0;
			if (Pair.Value.IsValid() && Pair.Value->TryGetNumber(Count))
			{
				Parsed.Inventory.Add(Pair.Key, FMath::Max(0, FMath::RoundToInt(Count)));
			}
		}
	}
	if (Root->TryGetObjectField(TEXT("npcTalkCounts"), SubObj) && SubObj->IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : (*SubObj)->Values)
		{
			double Count = 0.0;
			if (Pair.Value.IsValid() && Pair.Value->TryGetNumber(Count))
			{
				Parsed.NpcTalkCounts.Add(Pair.Key, FMath::Max(0, FMath::RoundToInt(Count)));
			}
		}
	}
	if (Root->TryGetObjectField(TEXT("encounterCooldownUntilUnix"), SubObj) && SubObj->IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : (*SubObj)->Values)
		{
			FString StrVal;
			if (Pair.Value.IsValid() && Pair.Value->TryGetString(StrVal))
			{
				int64 UnixTs = 0;
				LexFromString(UnixTs, *StrVal);
				Parsed.EncounterCooldownUntilUnix.Add(Pair.Key, UnixTs);
			}
		}
	}

	OutSnapshot = MoveTemp(Parsed);
	return true;
}

bool UShanheSaveSubsystem::SaveToFileAtomic(const FString& FilePath, const FShanheSaveSnapshot& Snapshot, FString& OutError)
{
	FString JsonStr;
	if (!SerializeSnapshotToJson(Snapshot, JsonStr))
	{
		OutError = TEXT("Failed to serialize save snapshot to JSON");
		return false;
	}

	IFileManager& FM = IFileManager::Get();
	const FString Dir = FPaths::GetPath(FilePath);
	if (!Dir.IsEmpty() && !FM.DirectoryExists(*Dir))
	{
		if (!FM.MakeDirectory(*Dir, true))
		{
			OutError = FString::Printf(TEXT("Failed to create save directory: %s"), *Dir);
			return false;
		}
	}

	const FString TmpPath = FilePath + TEXT(".tmp");
	const FString BakPath = FilePath + TEXT(".bak");

	// 1. 写入 .tmp
	if (!FFileHelper::SaveStringToFile(JsonStr, *TmpPath, FFileHelper::EEncodingOptions::ForceUTF8WithoutBOM))
	{
		OutError = FString::Printf(TEXT("Failed to write temporary save file: %s"), *TmpPath);
		return false;
	}

	// 2. 回读校验 .tmp，确认落盘字节完整可解析
	FString VerifyRaw;
	FShanheSaveSnapshot VerifySnap;
	bool bNewer = false;
	if (!FFileHelper::LoadFileToString(VerifyRaw, *TmpPath)
		|| !DeserializeAndValidateJson(VerifyRaw, VerifySnap, bNewer, OutError))
	{
		FM.Delete(*TmpPath, false, true);
		OutError = FString::Printf(TEXT("Temporary save read-back verification failed: %s"), *OutError);
		return false;
	}

	// 3. 若已有主档，先挪作 .bak 保留上一份健康存档
	if (FM.FileExists(*FilePath))
	{
		if (!FM.Move(*BakPath, *FilePath, true, true, false, true))
		{
			FM.Delete(*TmpPath, false, true);
			OutError = FString::Printf(TEXT("Failed to rotate existing save to backup: %s"), *BakPath);
			return false;
		}
	}

	// 4. 将已校验的 .tmp 改名落位为主档
	if (!FM.Move(*FilePath, *TmpPath, true, true, false, true))
	{
		OutError = FString::Printf(TEXT("Failed to promote temporary save into place: %s"), *FilePath);
		return false;
	}

	return true;
}

FShanheSaveLoadResult UShanheSaveSubsystem::LoadFromFile(const FString& FilePath)
{
	FShanheSaveLoadResult Result;
	IFileManager& FM = IFileManager::Get();

	FString PrimaryErr;
	if (FM.FileExists(*FilePath))
	{
		FString Raw;
		bool bNewer = false;
		if (FFileHelper::LoadFileToString(Raw, *FilePath)
			&& DeserializeAndValidateJson(Raw, Result.Snapshot, bNewer, PrimaryErr))
		{
			Result.bSuccess = true;
			Result.bRecoveredFromBackup = false;
			return Result;
		}
		if (bNewer)
		{
			// 来自更新版本的存档直接拒绝，不得静默回退旧备份
			Result.bSuccess = false;
			Result.bRefusedNewerVersion = true;
			Result.ErrorMessage = PrimaryErr;
			return Result;
		}
	}
	else
	{
		PrimaryErr = TEXT("Primary save file not found");
	}

	// 主档缺失或损坏时，仅当 .bak 自身校验完全通过才标 bRecoveredFromBackup = true
	const FString BakPath = FilePath + TEXT(".bak");
	if (FM.FileExists(*BakPath))
	{
		FString BakRaw;
		FString BakErr;
		bool bBakNewer = false;
		if (FFileHelper::LoadFileToString(BakRaw, *BakPath)
			&& DeserializeAndValidateJson(BakRaw, Result.Snapshot, bBakNewer, BakErr))
		{
			Result.bSuccess = true;
			Result.bRecoveredFromBackup = true;
			Result.ErrorMessage = FString::Printf(TEXT("Recovered from backup after primary error: %s"), *PrimaryErr);
			return Result;
		}
		Result.bRefusedNewerVersion = bBakNewer;
		Result.ErrorMessage = FString::Printf(TEXT("Primary failed (%s); backup failed (%s)"), *PrimaryErr, *BakErr);
		return Result;
	}

	Result.ErrorMessage = PrimaryErr;
	return Result;
}

bool UShanheSaveSubsystem::SaveSlotAtomic(const FString& SlotName, const FShanheSaveSnapshot& Snapshot, FString& OutError)
{
	const FString Path = GetSlotFilePath(SlotName);
	const bool bOk = SaveToFileAtomic(Path, Snapshot, OutError);
	OnSaveCompleted.Broadcast(SanitizeSlotName(SlotName), bOk);
	return bOk;
}

FShanheSaveLoadResult UShanheSaveSubsystem::LoadSlot(const FString& SlotName)
{
	return LoadFromFile(GetSlotFilePath(SlotName));
}

bool UShanheSaveSubsystem::AutoSaveIfDue(const FShanheSaveSnapshot& Snapshot, float MinIntervalSeconds, FString& OutError)
{
	const double Now = FPlatformTime::Seconds();
	if (Now - LastAutoSaveSeconds < static_cast<double>(FMath::Max(1.0f, MinIntervalSeconds)))
	{
		return false;
	}
	const bool bOk = SaveSlotAtomic(TEXT("autosave"), Snapshot, OutError);
	if (bOk)
	{
		LastAutoSaveSeconds = Now;
	}
	return bOk;
}

bool UShanheSaveSubsystem::DeleteSlot(const FString& SlotName)
{
	IFileManager& FM = IFileManager::Get();
	const FString Base = GetSlotFilePath(SlotName);
	bool bDeletedAny = false;
	for (const FString& Target : { Base, Base + TEXT(".bak"), Base + TEXT(".tmp") })
	{
		if (FM.FileExists(*Target))
		{
			bDeletedAny |= FM.Delete(*Target, false, true);
		}
	}
	return bDeletedAny;
}

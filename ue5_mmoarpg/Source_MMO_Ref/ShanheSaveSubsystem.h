// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 Crash-Safe Atomic Local Save Subsystem (.tmp -> verify -> .bak -> rename).

#pragma once

#include "CoreMinimal.h"
#include "Subsystems/GameInstanceSubsystem.h"
#include "ShanheSaveSubsystem.generated.h"

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheSaveSnapshot
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Version = 1;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	FString MapName = TEXT("L_QingxiVillage");

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	FVector PlayerLocationCm = FVector::ZeroVector;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	float PlayerYawDeg = 0.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Level = 1;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Cultivation = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Hp = 100;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 MaxHp = 100;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Qi = 50;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 MaxQi = 50;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Gold = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 Reputation = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	int32 WorldSeed = 20261121;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	TMap<FString, FString> QuestStates;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	TMap<FString, bool> Flags;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	TMap<FString, int32> Inventory;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	TMap<FString, int32> NpcTalkCounts;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	TMap<FString, int64> EncounterCooldownUntilUnix;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Save")
	FString SavedAtIsoUtc;
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheSaveLoadResult
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Save")
	bool bSuccess = false;

	/** 仅当主档损坏/缺失且 .bak 自身校验通过时才为 true */
	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Save")
	bool bRecoveredFromBackup = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Save")
	bool bRefusedNewerVersion = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Save")
	FString ErrorMessage;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Save")
	FShanheSaveSnapshot Snapshot;
};

DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FOnShanheSaveCompleted, const FString&, SlotName, bool, bSuccess);

UCLASS()
class SHANHEMMO_API UShanheSaveSubsystem : public UGameInstanceSubsystem
{
	GENERATED_BODY()

public:
	static constexpr int32 CurrentSaveVersion = 1;

	UFUNCTION(BlueprintPure, Category = "Shanhe|Save")
	static FString GetSlotFilePath(const FString& SlotName);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|Save")
	bool SaveSlotAtomic(const FString& SlotName, const FShanheSaveSnapshot& Snapshot, FString& OutError);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|Save")
	FShanheSaveLoadResult LoadSlot(const FString& SlotName);

	/** 自动存档走独立槽位 autosave，受最小间隔节流保护，不覆盖手动槽位 */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Save")
	bool AutoSaveIfDue(const FShanheSaveSnapshot& Snapshot, float MinIntervalSeconds, FString& OutError);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|Save")
	bool DeleteSlot(const FString& SlotName);

	// 纯数据与文件级静态方法（供无 World 自动化测试直接调用）
	static bool SerializeSnapshotToJson(const FShanheSaveSnapshot& Snapshot, FString& OutJson);
	static bool DeserializeAndValidateJson(
		const FString& InJson,
		FShanheSaveSnapshot& OutSnapshot,
		bool& bOutNewerVersion,
		FString& OutError);
	static bool SaveToFileAtomic(const FString& FilePath, const FShanheSaveSnapshot& Snapshot, FString& OutError);
	static FShanheSaveLoadResult LoadFromFile(const FString& FilePath);

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|Save")
	FOnShanheSaveCompleted OnSaveCompleted;

private:
	static FString SanitizeSlotName(const FString& SlotName);
	static bool MigrateJsonObject(TSharedPtr<class FJsonObject> RootObj, int32& InOutVersion, FString& OutError);

	double LastAutoSaveSeconds = -1e9;
};

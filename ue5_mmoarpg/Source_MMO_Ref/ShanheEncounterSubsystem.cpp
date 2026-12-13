// Copyright (c) Shanhe Studio. All Rights Reserved.

#include "ShanheEncounterSubsystem.h"
#include "Math/RandomStream.h"

void UShanheEncounterSubsystem::BindDataTables(UDataTable* InEncounters, UDataTable* InGrowth)
{
	EncountersTable = InEncounters;
	GrowthTable = InGrowth;
}

bool UShanheEncounterSubsystem::IsLevelInBand(int32 PlayerLevel, const FString& LevelBand)
{
	FString Left, Right;
	if (!LevelBand.Split(TEXT("-"), &Left, &Right))
	{
		return true;
	}
	const int32 MinLv = FCString::Atoi(*Left);
	const int32 MaxLv = FCString::Atoi(*Right);
	// 等级越高仍可触发低阶机缘，但不提前刷出高阶机缘（仅当低于下限时过滤）
	if (MinLv > 0 && PlayerLevel < MinLv)
	{
		return false;
	}
	return MaxLv <= 0 || PlayerLevel <= MaxLv || MinLv <= PlayerLevel;
}

float UShanheEncounterSubsystem::GetRarityMultiplier(const FString& Rarity)
{
	if (Rarity == TEXT("legendary")) return 0.05f;
	if (Rarity == TEXT("rare")) return 0.25f;
	return 0.70f;
}

bool UShanheEncounterSubsystem::MatchesEncounterContext(
	const FName& RowName,
	const FShanheEncounterRow& Row,
	const FShanheEncounterQueryContext& Context)
{
	// 1. 冷却检查
	if (const int64* UntilTs = Context.CooldownUntilUnix.Find(RowName.ToString()))
	{
		if (Context.CurrentUnixSeconds > 0 && Context.CurrentUnixSeconds < *UntilTs)
		{
			return false;
		}
	}

	// 2. 区域标签交集
	if (Row.RegionTags.Num() > 0 && Context.RegionTags.Num() > 0)
	{
		bool bAnyTag = false;
		for (const FString& Tag : Row.RegionTags)
		{
			if (Context.RegionTags.Contains(Tag))
			{
				bAnyTag = true;
				break;
			}
		}
		if (!bAnyTag)
		{
			return false;
		}
	}

	// 3. 等级段门槛
	if (!IsLevelInBand(Context.PlayerLevel, Row.LevelBand))
	{
		return false;
	}

	// 4. 触发条件（time / weather / flag）
	if (Row.TriggerType == TEXT("time") && !Row.TriggerValue.IsEmpty())
	{
		if (Context.TimeOfDay != Row.TriggerValue)
		{
			return false;
		}
	}
	else if (Row.TriggerType == TEXT("weather") && !Row.TriggerValue.IsEmpty())
	{
		if (Context.Weather != Row.TriggerValue)
		{
			return false;
		}
	}
	else if (Row.TriggerType == TEXT("flag") && !Row.TriggerValue.IsEmpty())
	{
		const bool* FlagVal = Context.Flags.Find(Row.TriggerValue);
		if (!FlagVal || !(*FlagVal))
		{
			return false;
		}
	}

	return true;
}

bool UShanheEncounterSubsystem::RollEncounterForRegion(
	const FShanheEncounterQueryContext& Context,
	int32 Seed,
	FName& OutRowName,
	FShanheEncounterRow& OutEncounter) const
{
	if (!EncountersTable)
	{
		return false;
	}

	struct FCandidate
	{
		FName RowName;
		const FShanheEncounterRow* Row = nullptr;
		float EffectiveWeight = 0.0f;
	};

	TArray<FCandidate> Candidates;
	float TotalWeight = 0.0f;

	for (const FName& RowName : EncountersTable->GetRowNames())
	{
		const FShanheEncounterRow* Row = EncountersTable->FindRow<FShanheEncounterRow>(RowName, TEXT("RollEncounterForRegion"));
		if (!Row || Row->Weight <= 0)
		{
			continue;
		}
		if (!MatchesEncounterContext(RowName, *Row, Context))
		{
			continue;
		}
		const float EffW = static_cast<float>(Row->Weight) * GetRarityMultiplier(Row->Rarity);
		if (EffW > 0.0f)
		{
			Candidates.Add({ RowName, Row, EffW });
			TotalWeight += EffW;
		}
	}

	if (Candidates.Num() == 0 || TotalWeight <= 0.0f)
	{
		return false;
	}

	FRandomStream Stream(Seed);
	float Pick = Stream.FRandRange(0.0f, TotalWeight);
	for (const FCandidate& Cand : Candidates)
	{
		Pick -= Cand.EffectiveWeight;
		if (Pick <= 0.0f)
		{
			OutRowName = Cand.RowName;
			OutEncounter = *Cand.Row;
			return true;
		}
	}

	OutRowName = Candidates.Last().RowName;
	OutEncounter = *Candidates.Last().Row;
	return true;
}

FShanheGrowthProgress UShanheEncounterSubsystem::ApplyCultivationGain(
	int32 CurrentLevel,
	int32 CurrentCultivation,
	int32 GainAmount) const
{
	FShanheGrowthProgress Out;
	Out.Level = FMath::Max(1, CurrentLevel);
	Out.Cultivation = FMath::Max(0, CurrentCultivation + FMath::Max(0, GainAmount));
	Out.LevelsGained = 0;

	if (!GrowthTable)
	{
		return Out;
	}

	auto FindLevelRow = [this](int32 Lvl) -> const FShanheGrowthRow*
	{
		const FName RowKey(*FString::Printf(TEXT("Lv_%02d"), Lvl));
		return GrowthTable->FindRow<FShanheGrowthRow>(RowKey, TEXT("ApplyCultivationGain"));
	};

	while (true)
	{
		const FShanheGrowthRow* Row = FindLevelRow(Out.Level);
		if (!Row)
		{
			break;
		}
		Out.RealmName = Row->Realm;
		if (Row->XpToNext <= 0 || Out.Cultivation < Row->XpToNext)
		{
			break;
		}
		Out.Cultivation -= Row->XpToNext;
		Out.Level += 1;
		Out.LevelsGained += 1;
	}

	if (const FShanheGrowthRow* FinalRow = FindLevelRow(Out.Level))
	{
		Out.RealmName = FinalRow->Realm;
	}
	return Out;
}

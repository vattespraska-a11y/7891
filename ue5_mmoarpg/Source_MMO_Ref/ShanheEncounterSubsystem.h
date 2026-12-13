// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 Encounter & Growth Realm Subsystem (DT_ShanheEncounters + DT_ShanheGrowth).

#pragma once

#include "CoreMinimal.h"
#include "Subsystems/GameInstanceSubsystem.h"
#include "Engine/DataTable.h"
#include "ShanheDataTables.h"
#include "ShanheEncounterSubsystem.generated.h"

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheEncounterQueryContext
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	TArray<FString> RegionTags;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	int32 PlayerLevel = 1;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	FString TimeOfDay = TEXT("day");

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	FString Weather = TEXT("clear");

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	int64 CurrentUnixSeconds = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	TMap<FString, bool> Flags;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Encounter")
	TMap<FString, int64> CooldownUntilUnix;
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheGrowthProgress
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Growth")
	int32 Level = 1;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Growth")
	int32 Cultivation = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Growth")
	int32 LevelsGained = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Growth")
	FString RealmName;
};

UCLASS()
class SHANHEMMO_API UShanheEncounterSubsystem : public UGameInstanceSubsystem
{
	GENERATED_BODY()

public:
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Encounter")
	void BindDataTables(UDataTable* InEncounters, UDataTable* InGrowth);

	/** 在指定区域与世界状态下，按稀有度与权重随机抽取一条可用机缘（可由固定种子复现） */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Encounter")
	bool RollEncounterForRegion(
		const FShanheEncounterQueryContext& Context,
		int32 Seed,
		FName& OutRowName,
		FShanheEncounterRow& OutEncounter) const;

	/** 计算修为增加后的等级与境界（严格遵循 DT_ShanheGrowth） */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Growth")
	FShanheGrowthProgress ApplyCultivationGain(int32 CurrentLevel, int32 CurrentCultivation, int32 GainAmount) const;

	// 纯逻辑辅助函数（便于无 World 自动化测试）
	static bool IsLevelInBand(int32 PlayerLevel, const FString& LevelBand);
	static bool MatchesEncounterContext(
		const FName& RowName,
		const FShanheEncounterRow& Row,
		const FShanheEncounterQueryContext& Context);
	static float GetRarityMultiplier(const FString& Rarity);

protected:
	UPROPERTY()
	TObjectPtr<UDataTable> EncountersTable;

	UPROPERTY()
	TObjectPtr<UDataTable> GrowthTable;
};

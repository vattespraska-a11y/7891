// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 DataTable Row Structs matching ue5_mmoarpg/DataTables/DT_*.json 1:1.

#pragma once

#include "CoreMinimal.h"
#include "Engine/DataTable.h"
#include "Engine/Texture2D.h"
#include "ShanheDataTables.generated.h"

/** 境界与修为成长表（对应 DT_ShanheGrowth.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheGrowthRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Growth")
	int32 Level = 1;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Growth")
	FString Realm;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Growth")
	int32 XpToNext = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Growth")
	FString LevelBandId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Growth")
	FString LevelBandLabel;
};

/** 江湖机缘/遭遇表（对应 DT_ShanheEncounters.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheEncounterRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString Kind;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString Rarity;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	int32 Weight = 1;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	TArray<FString> RegionTags;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString LevelBand;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString TriggerType;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString TriggerValue;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	int32 CooldownMinutes = 24;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString Title;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString Prompt;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	int32 CultivationReward = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	int32 HpDelta = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString RewardItemId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	int32 RewardItemCount = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString LoreId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Encounter")
	FString NarrativeText;
};

/** 散人 NPC 身份表（对应 DT_ShanheNpcIdentities.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheNpcIdentityRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FString Label;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FString CharacterTemplateId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FLinearColor TintColor = FLinearColor::White;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	float HeightCm = 170.0f;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	TSoftObjectPtr<UTexture2D> PortraitTexture;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FString VoicePersonality;
};

/** NPC 性格语库表（对应 DT_ShanheNpcPersonalities.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheNpcPersonalityRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FString Label;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	TArray<FString> Greetings;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	TArray<FString> IdleLines;
};

/** 各区域 NPC 生成配额表（对应 DT_ShanheNpcPlacements.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheNpcPlacementRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	FString RegionId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|NPC")
	int32 NpcCount = 0;
};

/** 区域地貌与 POI 配置表（对应 DT_ShanheRegions.json，坐标已转为厘米） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheRegionRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FString DisplayName;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	int32 ChunkX = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	int32 ChunkY = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FString FeatureType;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	TArray<FString> Tags;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FLinearColor GrassPrimaryColor = FLinearColor::Green;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FLinearColor DirtPrimaryColor = FLinearColor::Gray;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FLinearColor StoneColor = FLinearColor::Gray;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	FLinearColor RegionTint = FLinearColor::White;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|World")
	TArray<FVector2D> PoiLocationsCm;
};

/** 隐藏传闻对话表（对应 DT_ShanheHiddenDialogues.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheHiddenDialogueRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString IdentityId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString RegionId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	int32 Priority = 0;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString ConditionsJson;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TArray<FString> Lines;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SetFlagsJson;
};

/** 剧情说话人与立绘表（对应 DT_ShanheDialogueSpeakers.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueSpeakerRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString DisplayName;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString AppearanceDesc;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString PanelSide;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TSoftObjectPtr<UTexture2D> DefaultPortrait;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TArray<FString> Expressions;
};

/** 交互点对话优先级列表（对应 DT_ShanheDialoguePoints.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialoguePointRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SceneId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TArray<FString> DialogueIds;
};

/** 剧情对话入口表（对应 DT_ShanheDialogues.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueEntryRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Chapter;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString TriggerScene;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString TriggerPoint;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString EntryNodeId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	bool bReplayable = false;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString ConditionsJson;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString DesignNote;
};

/** 剧情对话节点表（对应 DT_ShanheDialogueNodes.json） */
USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueNodeRow : public FTableRowBase
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Chapter;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString DialogueId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SpeakerId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString NameOverride;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Expression;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString LocKey;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Text;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString NextNodeId;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	bool bIsEnd = false;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString ConditionsJson;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString ChoicesJson;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SetFlagsJson;

	UPROPERTY(EditAnywhere, BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString EffectsJson;
};

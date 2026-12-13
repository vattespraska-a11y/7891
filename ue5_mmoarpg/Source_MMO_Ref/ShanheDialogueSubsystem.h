// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 DataTable-Driven Dialogue & Hidden Rumor Subsystem.
// Implements three-valued condition logic (True/False/Unknown) and commit-on-end transactions.

#pragma once

#include "CoreMinimal.h"
#include "Subsystems/GameInstanceSubsystem.h"
#include "Engine/DataTable.h"
#include "ShanheDataTables.h"
#include "ShanheDialogueSubsystem.generated.h"

UENUM(BlueprintType)
enum class EShanheTriBool : uint8
{
	False = 0,
	True = 1,
	Unknown = 2
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueChoiceView
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString ChoiceId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Text;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString LocKey;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString NextNodeId;
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueNodeView
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString DialogueId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString NodeId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SpeakerId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString SpeakerDisplayName;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString PanelSide = TEXT("right");

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Expression = TEXT("default");

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TSoftObjectPtr<UTexture2D> PortraitTexture;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString LocKey;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Text;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString NextNodeId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	bool bIsEnd = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	bool bIsNarratorTransition = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	TArray<FShanheDialogueChoiceView> Choices;
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheDialogueEffect
{
	GENERATED_BODY()

	/** questEvent 或 startBattle */
	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString Type;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString QuestId;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString EventName;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|Dialogue")
	FString BattleId;
};

USTRUCT(BlueprintType)
struct SHANHEMMO_API FShanheHiddenCheckContext
{
	GENERATED_BODY()

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	int32 NpcTalkCount = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	int32 TotalTalkCount = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	int32 Reputation = 0;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	FString TimeOfDay = TEXT("day");

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	FString Weather = TEXT("clear");

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	bool bAnyEncounterUsed = false;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	TArray<FString> UsedEncounterRarities;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Shanhe|Dialogue")
	TMap<FString, int32> Inventory;
};

DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanheDialogueNodePresented, const FShanheDialogueNodeView&, NodeView);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FOnShanheDialogueCommitted, const FString&, DialogueId, const TArray<FShanheDialogueEffect>&, Effects);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanheDialogueCancelled, const FString&, DialogueId);

UCLASS()
class SHANHEMMO_API UShanheDialogueSubsystem : public UGameInstanceSubsystem
{
	GENERATED_BODY()

public:
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	void BindDataTables(
		UDataTable* InSpeakers,
		UDataTable* InPoints,
		UDataTable* InDialogues,
		UDataTable* InNodes,
		UDataTable* InHiddenDialogues);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	void SetQuestState(const FString& QuestId, const FString& State);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	void SetFlag(const FString& FlagKey, bool bValue);

	UFUNCTION(BlueprintPure, Category = "Shanhe|Dialogue")
	bool GetFlag(const FString& FlagKey, bool bDefaultValue = false) const;

	UFUNCTION(BlueprintPure, Category = "Shanhe|Dialogue")
	const TMap<FString, FString>& GetQuestStates() const { return QuestStates; }

	UFUNCTION(BlueprintPure, Category = "Shanhe|Dialogue")
	const TMap<FString, bool>& GetFlags() const { return Flags; }

	/** 按交互点优先级选择首条条件为 True 的对话并开始播放 */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	bool StartInteractionPoint(const FString& PointId, FShanheDialogueNodeView& OutFirstNode);

	/** 继续当前无选项节点；若当前为结束节点则提交全部缓存的 setFlags 与 effects */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	bool AdvanceDialogue(FShanheDialogueNodeView& OutNextNode, bool& bOutFinished);

	/** 选择分支选项（传入当前可见 Choices 的索引） */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	bool ChooseOption(int32 ChoiceIndex, FShanheDialogueNodeView& OutNextNode, bool& bOutFinished);

	/** 取消对话：丢弃本轮路径上尚未提交的所有 setFlags 与 effects */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	void CancelDialogue();

	UFUNCTION(BlueprintPure, Category = "Shanhe|Dialogue")
	bool IsDialogueActive() const { return bActive; }

	/** 匹配指定身份与区域的最高优先级未触发隐藏传闻 */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	bool FindMatchingHiddenDialogue(
		const FString& IdentityId,
		const FString& RegionId,
		const FShanheHiddenCheckContext& Context,
		FName& OutRowName,
		FShanheHiddenDialogueRow& OutRow) const;

	/** 提交隐藏传闻写入的 dlg.hidden.* 标记 */
	UFUNCTION(BlueprintCallable, Category = "Shanhe|Dialogue")
	void CommitHiddenDialogueFlags(const FShanheHiddenDialogueRow& Row);

	// 纯逻辑三值求值函数（供无 World C++ 自动化测试直接调用）
	static EShanheTriBool EvaluateConditionListJson(
		const FString& ConditionsJson,
		const TMap<FString, FString>& InQuestStates,
		const TMap<FString, bool>& InFlags);

	static bool EvaluateHiddenConditionsJson(
		const FString& ConditionsJson,
		const FShanheHiddenCheckContext& Context);

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|Dialogue")
	FOnShanheDialogueNodePresented OnDialogueNodePresented;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|Dialogue")
	FOnShanheDialogueCommitted OnDialogueCommitted;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|Dialogue")
	FOnShanheDialogueCancelled OnDialogueCancelled;

protected:
	UPROPERTY()
	TObjectPtr<UDataTable> SpeakersTable;

	UPROPERTY()
	TObjectPtr<UDataTable> PointsTable;

	UPROPERTY()
	TObjectPtr<UDataTable> DialoguesTable;

	UPROPERTY()
	TObjectPtr<UDataTable> NodesTable;

	UPROPERTY()
	TObjectPtr<UDataTable> HiddenDialoguesTable;

private:
	static EShanheTriBool EvaluateSingleCondition(
		const TSharedPtr<class FJsonObject>& CondObj,
		const TMap<FString, FString>& InQuestStates,
		const TMap<FString, bool>& InFlags);

	bool EnterNode(const FString& NodeId, FShanheDialogueNodeView& OutNodeView);
	void AccumulateNodeTransaction(const FShanheDialogueNodeRow& NodeRow);
	void CommitPendingTransaction();

	TMap<FString, FString> QuestStates;
	TMap<FString, bool> Flags;

	bool bActive = false;
	FString ActiveDialogueId;
	FShanheDialogueNodeView ActiveNodeView;
	TMap<FString, bool> PendingSetFlags;
	TArray<FShanheDialogueEffect> PendingEffects;
};

// Copyright (c) Shanhe Studio. All Rights Reserved.

#include "ShanheDialogueSubsystem.h"
#include "Dom/JsonObject.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"

namespace
{
	bool ParseJsonArray(const FString& JsonStr, TArray<TSharedPtr<FJsonValue>>& OutArr)
	{
		if (JsonStr.IsEmpty() || JsonStr == TEXT("[]"))
		{
			OutArr.Reset();
			return true;
		}
		TSharedRef<TJsonReader<>> Reader = TJsonReaderFactory<>::Create(JsonStr);
		return FJsonSerializer::Deserialize(Reader, OutArr);
	}

	bool ParseJsonObject(const FString& JsonStr, TSharedPtr<FJsonObject>& OutObj)
	{
		if (JsonStr.IsEmpty() || JsonStr == TEXT("{}"))
		{
			OutObj = MakeShared<FJsonObject>();
			return true;
		}
		TSharedRef<TJsonReader<>> Reader = TJsonReaderFactory<>::Create(JsonStr);
		return FJsonSerializer::Deserialize(Reader, OutObj) && OutObj.IsValid();
	}
}

void UShanheDialogueSubsystem::BindDataTables(
	UDataTable* InSpeakers,
	UDataTable* InPoints,
	UDataTable* InDialogues,
	UDataTable* InNodes,
	UDataTable* InHiddenDialogues)
{
	SpeakersTable = InSpeakers;
	PointsTable = InPoints;
	DialoguesTable = InDialogues;
	NodesTable = InNodes;
	HiddenDialoguesTable = InHiddenDialogues;
}

void UShanheDialogueSubsystem::SetQuestState(const FString& QuestId, const FString& State)
{
	QuestStates.Add(QuestId, State);
}

void UShanheDialogueSubsystem::SetFlag(const FString& FlagKey, bool bValue)
{
	Flags.Add(FlagKey, bValue);
}

bool UShanheDialogueSubsystem::GetFlag(const FString& FlagKey, bool bDefaultValue) const
{
	if (const bool* Found = Flags.Find(FlagKey))
	{
		return *Found;
	}
	return bDefaultValue;
}

EShanheTriBool UShanheDialogueSubsystem::EvaluateSingleCondition(
	const TSharedPtr<FJsonObject>& CondObj,
	const TMap<FString, FString>& InQuestStates,
	const TMap<FString, bool>& InFlags)
{
	if (!CondObj.IsValid())
	{
		return EShanheTriBool::Unknown;
	}

	// 取反包装 {"not": { ... }}：三值逻辑下 not(Unknown) == Unknown
	const TSharedPtr<FJsonObject>* NotSub = nullptr;
	if (CondObj->TryGetObjectField(TEXT("not"), NotSub) && NotSub && NotSub->IsValid())
	{
		const EShanheTriBool Inner = EvaluateSingleCondition(*NotSub, InQuestStates, InFlags);
		if (Inner == EShanheTriBool::True) return EShanheTriBool::False;
		if (Inner == EShanheTriBool::False) return EShanheTriBool::True;
		return EShanheTriBool::Unknown;
	}

	// 任务状态判断 {"quest": "...", "equals": "..."} 或 {"quest": "...", "in": [...]}
	FString QuestKey;
	if (CondObj->TryGetStringField(TEXT("quest"), QuestKey))
	{
		const FString* CurState = InQuestStates.Find(QuestKey);
		if (!CurState || *CurState == TEXT("unknown") || *CurState == TEXT("disabled"))
		{
			return EShanheTriBool::Unknown;
		}
		FString Expected;
		if (CondObj->TryGetStringField(TEXT("equals"), Expected))
		{
			return (*CurState == Expected) ? EShanheTriBool::True : EShanheTriBool::False;
		}
		const TArray<TSharedPtr<FJsonValue>>* InList = nullptr;
		if (CondObj->TryGetArrayField(TEXT("in"), InList) && InList)
		{
			for (const TSharedPtr<FJsonValue>& Val : *InList)
			{
				FString Candidate;
				if (Val.IsValid() && Val->TryGetString(Candidate) && *CurState == Candidate)
				{
					return EShanheTriBool::True;
				}
			}
			return EShanheTriBool::False;
		}
		return EShanheTriBool::Unknown;
	}

	// 标记判断 {"flag": "...", "equals": true/false/null}
	FString FlagKey;
	if (CondObj->TryGetStringField(TEXT("flag"), FlagKey))
	{
		const TSharedPtr<FJsonValue> EqVal = CondObj->TryGetField(TEXT("equals"));
		if (!EqVal.IsValid())
		{
			return EShanheTriBool::Unknown;
		}
		const bool* Found = InFlags.Find(FlagKey);
		if (EqVal->IsNull())
		{
			return (Found == nullptr) ? EShanheTriBool::True : EShanheTriBool::False;
		}
		bool bExpected = false;
		if (EqVal->TryGetBool(bExpected))
		{
			// 缺失标记按 null 处理：既不等于 true 也不等于 false
			if (!Found)
			{
				return EShanheTriBool::False;
			}
			return (*Found == bExpected) ? EShanheTriBool::True : EShanheTriBool::False;
		}
		return EShanheTriBool::Unknown;
	}

	return EShanheTriBool::Unknown;
}

EShanheTriBool UShanheDialogueSubsystem::EvaluateConditionListJson(
	const FString& ConditionsJson,
	const TMap<FString, FString>& InQuestStates,
	const TMap<FString, bool>& InFlags)
{
	TArray<TSharedPtr<FJsonValue>> Arr;
	if (!ParseJsonArray(ConditionsJson, Arr))
	{
		return EShanheTriBool::Unknown;
	}
	if (Arr.Num() == 0)
	{
		return EShanheTriBool::True;
	}

	bool bSawUnknown = false;
	for (const TSharedPtr<FJsonValue>& Item : Arr)
	{
		const TSharedPtr<FJsonObject>* ObjPtr = nullptr;
		if (!Item.IsValid() || !Item->TryGetObject(ObjPtr) || !ObjPtr || !ObjPtr->IsValid())
		{
			bSawUnknown = true;
			continue;
		}
		const EShanheTriBool R = EvaluateSingleCondition(*ObjPtr, InQuestStates, InFlags);
		if (R == EShanheTriBool::False)
		{
			return EShanheTriBool::False;
		}
		if (R == EShanheTriBool::Unknown)
		{
			bSawUnknown = true;
		}
	}
	return bSawUnknown ? EShanheTriBool::Unknown : EShanheTriBool::True;
}

bool UShanheDialogueSubsystem::StartInteractionPoint(const FString& PointId, FShanheDialogueNodeView& OutFirstNode)
{
	if (!PointsTable || !DialoguesTable || !NodesTable)
	{
		return false;
	}

	const FShanheDialoguePointRow* PointRow = PointsTable->FindRow<FShanheDialoguePointRow>(FName(*PointId), TEXT("StartInteractionPoint"));
	if (!PointRow)
	{
		return false;
	}

	for (const FString& DialogueId : PointRow->DialogueIds)
	{
		const FShanheDialogueEntryRow* Entry = DialoguesTable->FindRow<FShanheDialogueEntryRow>(FName(*DialogueId), TEXT("StartInteractionPoint"));
		if (!Entry)
		{
			continue;
		}
		// 顶层三值求值：仅 True 命中，Unknown 等同 False
		if (EvaluateConditionListJson(Entry->ConditionsJson, QuestStates, Flags) == EShanheTriBool::True)
		{
			CancelDialogue();
			ActiveDialogueId = DialogueId;
			bActive = true;
			if (EnterNode(Entry->EntryNodeId, OutFirstNode))
			{
				return true;
			}
			CancelDialogue();
			return false;
		}
	}
	return false;
}

bool UShanheDialogueSubsystem::EnterNode(const FString& NodeId, FShanheDialogueNodeView& OutNodeView)
{
	if (!NodesTable || NodeId.IsEmpty())
	{
		return false;
	}
	const FShanheDialogueNodeRow* NodeRow = NodesTable->FindRow<FShanheDialogueNodeRow>(FName(*NodeId), TEXT("EnterNode"));
	if (!NodeRow)
	{
		return false;
	}

	// 节点条件不满足则视为取消，不提交事务
	if (EvaluateConditionListJson(NodeRow->ConditionsJson, QuestStates, Flags) != EShanheTriBool::True)
	{
		return false;
	}

	AccumulateNodeTransaction(*NodeRow);

	FShanheDialogueNodeView View;
	View.DialogueId = ActiveDialogueId;
	View.NodeId = NodeId;
	View.SpeakerId = NodeRow->SpeakerId;
	View.Expression = NodeRow->Expression.IsEmpty() ? TEXT("default") : NodeRow->Expression;
	View.LocKey = NodeRow->LocKey;
	View.Text = NodeRow->Text;
	View.NextNodeId = NodeRow->NextNodeId;
	View.bIsEnd = NodeRow->bIsEnd;
	View.bIsNarratorTransition = (NodeRow->SpeakerId == TEXT("narrator"));

	if (SpeakersTable)
	{
		if (const FShanheDialogueSpeakerRow* Sp = SpeakersTable->FindRow<FShanheDialogueSpeakerRow>(FName(*NodeRow->SpeakerId), TEXT("EnterNode")))
		{
			View.SpeakerDisplayName = NodeRow->NameOverride.IsEmpty() ? Sp->DisplayName : NodeRow->NameOverride;
			View.PanelSide = Sp->PanelSide;
			View.PortraitTexture = Sp->DefaultPortrait;
		}
	}
	if (View.SpeakerDisplayName.IsEmpty())
	{
		View.SpeakerDisplayName = NodeRow->NameOverride.IsEmpty() ? NodeRow->SpeakerId : NodeRow->NameOverride;
	}

	// 过滤当前可见分支选项
	TArray<TSharedPtr<FJsonValue>> ChoiceArr;
	if (ParseJsonArray(NodeRow->ChoicesJson, ChoiceArr))
	{
		for (const TSharedPtr<FJsonValue>& Val : ChoiceArr)
		{
			const TSharedPtr<FJsonObject>* ChoiceObj = nullptr;
			if (!Val.IsValid() || !Val->TryGetObject(ChoiceObj) || !ChoiceObj || !ChoiceObj->IsValid())
			{
				continue;
			}
			const TArray<TSharedPtr<FJsonValue>>* ChConds = nullptr;
			if ((*ChoiceObj)->TryGetArrayField(TEXT("conditions"), ChConds) && ChConds && ChConds->Num() > 0)
			{
				FString SubJson;
				TSharedRef<TJsonWriter<>> W = TJsonWriterFactory<>::Create(&SubJson);
				FJsonSerializer::Serialize(*ChConds, W);
				if (EvaluateConditionListJson(SubJson, QuestStates, Flags) != EShanheTriBool::True)
				{
					continue;
				}
			}

			FShanheDialogueChoiceView ChView;
			(*ChoiceObj)->TryGetStringField(TEXT("id"), ChView.ChoiceId);
			(*ChoiceObj)->TryGetStringField(TEXT("text"), ChView.Text);
			(*ChoiceObj)->TryGetStringField(TEXT("locKey"), ChView.LocKey);
			(*ChoiceObj)->TryGetStringField(TEXT("next"), ChView.NextNodeId);
			View.Choices.Add(MoveTemp(ChView));
		}
	}

	ActiveNodeView = View;
	OutNodeView = View;
	OnDialogueNodePresented.Broadcast(ActiveNodeView);
	return true;
}

void UShanheDialogueSubsystem::AccumulateNodeTransaction(const FShanheDialogueNodeRow& NodeRow)
{
	TSharedPtr<FJsonObject> FlagsObj;
	if (ParseJsonObject(NodeRow.SetFlagsJson, FlagsObj) && FlagsObj.IsValid())
	{
		for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : FlagsObj->Values)
		{
			// 仅允许写 dlg. 命名空间，防止对话脚本越权覆盖战斗/系统标记
			if (!Pair.Key.StartsWith(TEXT("dlg.")))
			{
				continue;
			}
			bool bVal = false;
			if (Pair.Value.IsValid() && Pair.Value->TryGetBool(bVal))
			{
				PendingSetFlags.Add(Pair.Key, bVal);
			}
		}
	}

	TArray<TSharedPtr<FJsonValue>> EffectsArr;
	if (ParseJsonArray(NodeRow.EffectsJson, EffectsArr))
	{
		for (const TSharedPtr<FJsonValue>& Val : EffectsArr)
		{
			const TSharedPtr<FJsonObject>* EffObj = nullptr;
			if (!Val.IsValid() || !Val->TryGetObject(EffObj) || !EffObj || !EffObj->IsValid())
			{
				continue;
			}
			FShanheDialogueEffect Eff;
			(*EffObj)->TryGetStringField(TEXT("type"), Eff.Type);
			(*EffObj)->TryGetStringField(TEXT("quest"), Eff.QuestId);
			(*EffObj)->TryGetStringField(TEXT("event"), Eff.EventName);
			(*EffObj)->TryGetStringField(TEXT("battleId"), Eff.BattleId);
			if (!Eff.Type.IsEmpty())
			{
				PendingEffects.Add(MoveTemp(Eff));
			}
		}
	}
}

void UShanheDialogueSubsystem::CommitPendingTransaction()
{
	for (const TPair<FString, bool>& Pair : PendingSetFlags)
	{
		Flags.Add(Pair.Key, Pair.Value);
	}
	const FString FinishedId = ActiveDialogueId;
	const TArray<FShanheDialogueEffect> CommittedEffects = PendingEffects;

	bActive = false;
	ActiveDialogueId.Reset();
	PendingSetFlags.Reset();
	PendingEffects.Reset();

	OnDialogueCommitted.Broadcast(FinishedId, CommittedEffects);
}

bool UShanheDialogueSubsystem::AdvanceDialogue(FShanheDialogueNodeView& OutNextNode, bool& bOutFinished)
{
	bOutFinished = false;
	if (!bActive || ActiveNodeView.Choices.Num() > 0)
	{
		return false;
	}
	if (ActiveNodeView.bIsEnd || ActiveNodeView.NextNodeId.IsEmpty())
	{
		CommitPendingTransaction();
		bOutFinished = true;
		return true;
	}
	if (!EnterNode(ActiveNodeView.NextNodeId, OutNextNode))
	{
		CancelDialogue();
		return false;
	}
	return true;
}

bool UShanheDialogueSubsystem::ChooseOption(int32 ChoiceIndex, FShanheDialogueNodeView& OutNextNode, bool& bOutFinished)
{
	bOutFinished = false;
	if (!bActive || !ActiveNodeView.Choices.IsValidIndex(ChoiceIndex))
	{
		return false;
	}
	const FString NextId = ActiveNodeView.Choices[ChoiceIndex].NextNodeId;
	if (NextId.IsEmpty())
	{
		CommitPendingTransaction();
		bOutFinished = true;
		return true;
	}
	if (!EnterNode(NextId, OutNextNode))
	{
		CancelDialogue();
		return false;
	}
	return true;
}

void UShanheDialogueSubsystem::CancelDialogue()
{
	if (!bActive)
	{
		return;
	}
	const FString CancelledId = ActiveDialogueId;
	bActive = false;
	ActiveDialogueId.Reset();
	PendingSetFlags.Reset();
	PendingEffects.Reset();
	OnDialogueCancelled.Broadcast(CancelledId);
}

bool UShanheDialogueSubsystem::EvaluateHiddenConditionsJson(
	const FString& ConditionsJson,
	const FShanheHiddenCheckContext& Context)
{
	TSharedPtr<FJsonObject> Obj;
	if (!ParseJsonObject(ConditionsJson, Obj) || !Obj.IsValid())
	{
		return false;
	}

	double Num = 0.0;
	if (Obj->TryGetNumberField(TEXT("talk_count_min"), Num) && Context.NpcTalkCount < FMath::RoundToInt(Num))
	{
		return false;
	}
	if (Obj->TryGetNumberField(TEXT("talk_total_min"), Num) && Context.TotalTalkCount < FMath::RoundToInt(Num))
	{
		return false;
	}
	if (Obj->TryGetNumberField(TEXT("reputation_min"), Num) && Context.Reputation < FMath::RoundToInt(Num))
	{
		return false;
	}

	FString ReqItem;
	if (Obj->TryGetStringField(TEXT("has_item"), ReqItem) && !ReqItem.IsEmpty())
	{
		int32 MinCount = 1;
		if (Obj->TryGetNumberField(TEXT("item_min"), Num))
		{
			MinCount = FMath::Max(1, FMath::RoundToInt(Num));
		}
		const int32* Owned = Context.Inventory.Find(ReqItem);
		if (!Owned || *Owned < MinCount)
		{
			return false;
		}
	}

	const TArray<TSharedPtr<FJsonValue>>* Arr = nullptr;
	if (Obj->TryGetArrayField(TEXT("time_of_day"), Arr) && Arr && Arr->Num() > 0)
	{
		bool bMatched = false;
		for (const TSharedPtr<FJsonValue>& V : *Arr)
		{
			FString S;
			if (V.IsValid() && V->TryGetString(S) && S == Context.TimeOfDay)
			{
				bMatched = true;
				break;
			}
		}
		if (!bMatched) return false;
	}

	if (Obj->TryGetArrayField(TEXT("weather"), Arr) && Arr && Arr->Num() > 0)
	{
		bool bMatched = false;
		for (const TSharedPtr<FJsonValue>& V : *Arr)
		{
			FString S;
			if (V.IsValid() && V->TryGetString(S) && S == Context.Weather)
			{
				bMatched = true;
				break;
			}
		}
		if (!bMatched) return false;
	}

	bool bReqEncUsed = false;
	if (Obj->TryGetBoolField(TEXT("encounter_used"), bReqEncUsed) && bReqEncUsed && !Context.bAnyEncounterUsed)
	{
		return false;
	}

	if (Obj->TryGetArrayField(TEXT("encounter_rarity_used"), Arr) && Arr && Arr->Num() > 0)
	{
		bool bMatched = false;
		for (const TSharedPtr<FJsonValue>& V : *Arr)
		{
			FString Rarity;
			if (V.IsValid() && V->TryGetString(Rarity) && Context.UsedEncounterRarities.Contains(Rarity))
			{
				bMatched = true;
				break;
			}
		}
		if (!bMatched) return false;
	}

	return true;
}

bool UShanheDialogueSubsystem::FindMatchingHiddenDialogue(
	const FString& IdentityId,
	const FString& RegionId,
	const FShanheHiddenCheckContext& Context,
	FName& OutRowName,
	FShanheHiddenDialogueRow& OutRow) const
{
	if (!HiddenDialoguesTable)
	{
		return false;
	}

	bool bFound = false;
	int32 BestPriority = MIN_int32;

	for (const FName& RowName : HiddenDialoguesTable->GetRowNames())
	{
		const FShanheHiddenDialogueRow* Row = HiddenDialoguesTable->FindRow<FShanheHiddenDialogueRow>(RowName, TEXT("FindMatchingHiddenDialogue"));
		if (!Row || Row->IdentityId != IdentityId || Row->RegionId != RegionId)
		{
			continue;
		}
		// 若该隐藏分支已触发过则跳过
		TSharedPtr<FJsonObject> FlagsObj;
		if (ParseJsonObject(Row->SetFlagsJson, FlagsObj) && FlagsObj.IsValid())
		{
			bool bAlreadySeen = false;
			for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : FlagsObj->Values)
			{
				if (GetFlag(Pair.Key, false))
				{
					bAlreadySeen = true;
					break;
				}
			}
			if (bAlreadySeen)
			{
				continue;
			}
		}
		if (!EvaluateHiddenConditionsJson(Row->ConditionsJson, Context))
		{
			continue;
		}
		if (!bFound || Row->Priority > BestPriority)
		{
			bFound = true;
			BestPriority = Row->Priority;
			OutRowName = RowName;
			OutRow = *Row;
		}
	}

	return bFound;
}

void UShanheDialogueSubsystem::CommitHiddenDialogueFlags(const FShanheHiddenDialogueRow& Row)
{
	TSharedPtr<FJsonObject> FlagsObj;
	if (!ParseJsonObject(Row.SetFlagsJson, FlagsObj) || !FlagsObj.IsValid())
	{
		return;
	}
	for (const TPair<FString, TSharedPtr<FJsonValue>>& Pair : FlagsObj->Values)
	{
		if (!Pair.Key.StartsWith(TEXT("dlg.hidden.")))
		{
			continue;
		}
		bool bVal = false;
		if (Pair.Value.IsValid() && Pair.Value->TryGetBool(bVal))
		{
			Flags.Add(Pair.Key, bVal);
		}
	}
}

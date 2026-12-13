// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 Headless Automation Tests for Save, Dialogue, and Encounter Core Logic.
// Run via:
//   UnrealEditor-Cmd.exe ShanheMMO.uproject -ExecCmds="Automation RunTest ShanheMMO;Quit" -unattended -nullrhi -nosplash

#include "Misc/AutomationTest.h"
#include "HAL/FileManager.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"
#include "ShanheDialogueSubsystem.h"
#include "ShanheEncounterSubsystem.h"
#include "ShanheSaveSubsystem.h"

#if WITH_DEV_AUTOMATION_TESTS

IMPLEMENT_SIMPLE_AUTOMATION_TEST(
	FShanheSaveAtomicRecoveryTest,
	"ShanheMMO.Save.AtomicRoundTripAndBackupRecovery",
	EAutomationTestFlags::EditorContext | EAutomationTestFlags::ProductFilter)

bool FShanheSaveAtomicRecoveryTest::RunTest(const FString& Parameters)
{
	const FString TestPath = FPaths::Combine(FPaths::ProjectSavedDir(), TEXT("ShanheSaves"), TEXT("_autotest_atomic.json"));
	IFileManager& FM = IFileManager::Get();
	FM.Delete(*TestPath, false, true);
	FM.Delete(*(TestPath + TEXT(".bak")), false, true);
	FM.Delete(*(TestPath + TEXT(".tmp")), false, true);

	FShanheSaveSnapshot First;
	First.Version = UShanheSaveSubsystem::CurrentSaveVersion;
	First.MapName = TEXT("L_QingxiVillage");
	First.Hp = 95;
	First.Gold = 120;
	First.PlayerLocationCm = FVector(1200.0, -450.0, 90.0);
	First.Flags.Add(TEXT("dlg.hidden.woodcutter.dusk"), true);

	FShanheSaveSnapshot Second = First;
	Second.Hp = 60;
	Second.Gold = 250;

	FString Err;
	TestTrue(TEXT("first atomic save succeeds"), UShanheSaveSubsystem::SaveToFileAtomic(TestPath, First, Err));
	TestTrue(TEXT("second atomic save rotates first to .bak"), UShanheSaveSubsystem::SaveToFileAtomic(TestPath, Second, Err));

	const FShanheSaveLoadResult Loaded = UShanheSaveSubsystem::LoadFromFile(TestPath);
	TestTrue(TEXT("primary load succeeds"), Loaded.bSuccess);
	TestFalse(TEXT("primary load did not need backup"), Loaded.bRecoveredFromBackup);
	TestEqual(TEXT("primary hp matches second save"), Loaded.Snapshot.Hp, 60);
	TestEqual(TEXT("primary gold matches second save"), Loaded.Snapshot.Gold, 250);

	// 模拟写入中途断电截断主档，验证自动从 .bak 恢复
	TestTrue(TEXT("corrupt primary file"), FFileHelper::SaveStringToFile(TEXT("{\"version\":1,\"mapNa"), *TestPath));
	const FShanheSaveLoadResult Recovered = UShanheSaveSubsystem::LoadFromFile(TestPath);
	TestTrue(TEXT("backup recovery succeeds"), Recovered.bSuccess);
	TestTrue(TEXT("marked recovered from backup"), Recovered.bRecoveredFromBackup);
	TestEqual(TEXT("recovered hp matches first save"), Recovered.Snapshot.Hp, 95);
	TestEqual(TEXT("recovered gold matches first save"), Recovered.Snapshot.Gold, 120);

	// 模拟更高版本存档，验证拒绝且不静默回退
	TestTrue(TEXT("write newer version primary"), FFileHelper::SaveStringToFile(TEXT("{\"version\":999,\"mapName\":\"L_QingxiVillage\"}"), *TestPath));
	const FShanheSaveLoadResult Refused = UShanheSaveSubsystem::LoadFromFile(TestPath);
	TestFalse(TEXT("newer version load fails"), Refused.bSuccess);
	TestTrue(TEXT("newer version flagged as refused"), Refused.bRefusedNewerVersion);
	TestFalse(TEXT("newer version does not silently fall back to .bak"), Refused.bRecoveredFromBackup);

	FM.Delete(*TestPath, false, true);
	FM.Delete(*(TestPath + TEXT(".bak")), false, true);
	FM.Delete(*(TestPath + TEXT(".tmp")), false, true);
	return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(
	FShanheDialogueTriBoolTest,
	"ShanheMMO.Dialogue.ThreeValuedConditionsAndHidden",
	EAutomationTestFlags::EditorContext | EAutomationTestFlags::ProductFilter)

bool FShanheDialogueTriBoolTest::RunTest(const FString& Parameters)
{
	TMap<FString, FString> Quests;
	Quests.Add(TEXT("main.zhouCommission"), TEXT("notAccepted"));
	Quests.Add(TEXT("side.bambooCompanions"), TEXT("disabled"));

	TMap<FString, bool> Flags;
	Flags.Add(TEXT("battle.liheng.won"), true);

	TestEqual(
		TEXT("empty conditions list evaluates True"),
		UShanheDialogueSubsystem::EvaluateConditionListJson(TEXT("[]"), Quests, Flags),
		EShanheTriBool::True);

	TestEqual(
		TEXT("matching quest + flag evaluates True"),
		UShanheDialogueSubsystem::EvaluateConditionListJson(
			TEXT("[{\"quest\":\"main.zhouCommission\",\"equals\":\"notAccepted\"},{\"flag\":\"battle.liheng.won\",\"equals\":true}]"),
			Quests,
			Flags),
		EShanheTriBool::True);

	TestEqual(
		TEXT("disabled side quest evaluates Unknown"),
		UShanheDialogueSubsystem::EvaluateConditionListJson(
			TEXT("[{\"quest\":\"side.bambooCompanions\",\"in\":[\"girlMet\",\"bothMet\"]}]"),
			Quests,
			Flags),
		EShanheTriBool::Unknown);

	TestEqual(
		TEXT("not(Unknown) stays Unknown"),
		UShanheDialogueSubsystem::EvaluateConditionListJson(
			TEXT("[{\"not\":{\"quest\":\"side.bambooCompanions\",\"equals\":\"completed\"}}]"),
			Quests,
			Flags),
		EShanheTriBool::Unknown);

	TestEqual(
		TEXT("missing flag equals null is True"),
		UShanheDialogueSubsystem::EvaluateConditionListJson(
			TEXT("[{\"flag\":\"dlg.liheng.postSeen\",\"equals\":null}]"),
			Quests,
			Flags),
		EShanheTriBool::True);

	FShanheHiddenCheckContext HiddenCtx;
	HiddenCtx.NpcTalkCount = 2;
	HiddenCtx.TimeOfDay = TEXT("dusk");
	TestTrue(
		TEXT("hidden woodcutter dusk matches"),
		UShanheDialogueSubsystem::EvaluateHiddenConditionsJson(
			TEXT("{\"talk_count_min\":2,\"time_of_day\":[\"dusk\",\"night\"]}"),
			HiddenCtx));

	HiddenCtx.TimeOfDay = TEXT("day");
	TestFalse(
		TEXT("hidden woodcutter day rejected"),
		UShanheDialogueSubsystem::EvaluateHiddenConditionsJson(
			TEXT("{\"talk_count_min\":2,\"time_of_day\":[\"dusk\",\"night\"]}"),
			HiddenCtx));

	return true;
}

IMPLEMENT_SIMPLE_AUTOMATION_TEST(
	FShanheEncounterFilterTest,
	"ShanheMMO.Encounter.ContextAndCooldownFiltering",
	EAutomationTestFlags::EditorContext | EAutomationTestFlags::ProductFilter)

bool FShanheEncounterFilterTest::RunTest(const FString& Parameters)
{
	FShanheEncounterRow Row;
	Row.Kind = TEXT("item");
	Row.Rarity = TEXT("legendary");
	Row.Weight = 6;
	Row.RegionTags = { TEXT("bamboo"), TEXT("forest") };
	Row.LevelBand = TEXT("11-20");
	Row.TriggerType = TEXT("flag");
	Row.TriggerValue = TEXT("dlg.hidden.woodcutter.dusk");

	FShanheEncounterQueryContext Ctx;
	Ctx.RegionTags = { TEXT("bamboo") };
	Ctx.PlayerLevel = 12;
	Ctx.CurrentUnixSeconds = 1000;
	Ctx.Flags.Add(TEXT("dlg.hidden.woodcutter.dusk"), true);

	TestTrue(TEXT("encounter matches when level, tag, flag satisfied"),
		UShanheEncounterSubsystem::MatchesEncounterContext(FName(TEXT("enc.bamboo.legend")), Row, Ctx));

	Ctx.PlayerLevel = 5;
	TestFalse(TEXT("encounter blocked below min level band"),
		UShanheEncounterSubsystem::MatchesEncounterContext(FName(TEXT("enc.bamboo.legend")), Row, Ctx));

	Ctx.PlayerLevel = 12;
	Ctx.CooldownUntilUnix.Add(TEXT("enc.bamboo.legend"), 2000);
	TestFalse(TEXT("encounter blocked while on cooldown"),
		UShanheEncounterSubsystem::MatchesEncounterContext(FName(TEXT("enc.bamboo.legend")), Row, Ctx));

	return true;
}

#endif // WITH_DEV_AUTOMATION_TESTS

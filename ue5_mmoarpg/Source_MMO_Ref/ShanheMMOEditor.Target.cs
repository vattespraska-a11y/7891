// Copyright (c) Shanhe Studio. All Rights Reserved.

using UnrealBuildTool;
using System.Collections.Generic;

public class ShanheMMOEditorTarget : TargetRules
{
	public ShanheMMOEditorTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Editor;
		DefaultBuildSettings = BuildSettingsVersion.V5;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("ShanheMMO");
	}
}

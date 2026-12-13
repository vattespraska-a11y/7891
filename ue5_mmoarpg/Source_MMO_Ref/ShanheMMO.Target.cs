// Copyright (c) Shanhe Studio. All Rights Reserved.

using UnrealBuildTool;
using System.Collections.Generic;

public class ShanheMMOTarget : TargetRules
{
	public ShanheMMOTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Game;
		DefaultBuildSettings = BuildSettingsVersion.V5;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("ShanheMMO");
	}
}

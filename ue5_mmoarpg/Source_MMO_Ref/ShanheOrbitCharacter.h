// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 360-deg Wuxia MMOARPG Character with Genshin/Naraka-style Orbit Camera & 20Hz Net Sync.

#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Character.h"
#include "ShanheOrbitCharacter.generated.h"

class USpringArmComponent;
class UCameraComponent;

UCLASS()
class SHANHEMMO_API AShanheOrbitCharacter : public ACharacter
{
	GENERATED_BODY()

public:
	AShanheOrbitCharacter();

	virtual void BeginPlay() override;
	virtual void Tick(float DeltaTime) override;
	virtual void SetupPlayerInputComponent(class UInputComponent* PlayerInputComponent) override;

protected:
	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Shanhe|Camera")
	TObjectPtr<USpringArmComponent> CameraBoom;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Shanhe|Camera")
	TObjectPtr<UCameraComponent> FollowCamera;

	UPROPERTY(EditDefaultsOnly, Category = "Shanhe|Camera")
	float MinArmLength = 220.0f;

	UPROPERTY(EditDefaultsOnly, Category = "Shanhe|Camera")
	float MaxArmLength = 820.0f;

	UPROPERTY(EditDefaultsOnly, Category = "Shanhe|Camera")
	float TargetArmLength = 420.0f;

	UPROPERTY(EditDefaultsOnly, Category = "Shanhe|Camera")
	float ZoomStep = 45.0f;

	UPROPERTY(EditDefaultsOnly, Category = "Shanhe|Combat")
	float DashImpulse = 1050.0f;

private:
	void MoveForward(float Value);
	void MoveRight(float Value);
	void CameraZoom(float Value);
	void CycleCameraPreset();
	void ResetCameraBehind();
	void ToggleMouseCursor();
	void PerformLightAttack();
	void PerformDashEvade();
	void CastSkill1();
	void CastSkill2();
	void CastSkill3();
	void CastSkill4();
	void CastSkillById(uint8 SkillId);

	int32 CameraPresetIndex = 1; // 0=Close(260), 1=Standard(420), 2=Vista(680)
	uint8 ComboStep = 0;
	float LastComboTime = 0.0f;
	float NetMoveAccum = 0.0f;
	bool bCursorUnlocked = false;
};

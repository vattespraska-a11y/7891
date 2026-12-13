// Copyright (c) Shanhe Studio. All Rights Reserved.

#include "ShanheOrbitCharacter.h"
#include "ShanheMmoNetSubsystem.h"
#include "Camera/CameraComponent.h"
#include "Components/CapsuleComponent.h"
#include "GameFramework/CharacterMovementComponent.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/SpringArmComponent.h"
#include "Engine/GameInstance.h"

AShanheOrbitCharacter::AShanheOrbitCharacter()
{
	PrimaryActorTick.bCanEverTick = true;

	GetCapsuleComponent()->InitCapsuleSize(38.0f, 92.0f);

	bUseControllerRotationPitch = false;
	bUseControllerRotationYaw = false;
	bUseControllerRotationRoll = false;

	if (UCharacterMovementComponent* Move = GetCharacterMovement())
	{
		Move->bOrientRotationToMovement = true;
		Move->RotationRate = FRotator(0.0f, 560.0f, 0.0f);
		Move->JumpZVelocity = 560.0f;
		Move->AirControl = 0.35f;
		Move->MaxWalkSpeed = 560.0f;
	}

	CameraBoom = CreateDefaultSubobject<USpringArmComponent>(TEXT("CameraBoom"));
	CameraBoom->SetupAttachment(RootComponent);
	CameraBoom->TargetArmLength = TargetArmLength;
	CameraBoom->bUsePawnControlRotation = true;
	CameraBoom->bEnableCameraLag = true;
	CameraBoom->CameraLagSpeed = 12.0f;
	CameraBoom->SocketOffset = FVector(0.0f, 0.0f, 65.0f);

	FollowCamera = CreateDefaultSubobject<UCameraComponent>(TEXT("FollowCamera"));
	FollowCamera->SetupAttachment(CameraBoom, USpringArmComponent::SocketName);
	FollowCamera->bUsePawnControlRotation = false;
}

void AShanheOrbitCharacter::BeginPlay()
{
	Super::BeginPlay();
}

void AShanheOrbitCharacter::Tick(float DeltaTime)
{
	Super::Tick(DeltaTime);

	if (CameraBoom)
	{
		CameraBoom->TargetArmLength = FMath::FInterpTo(CameraBoom->TargetArmLength, TargetArmLength, DeltaTime, 10.0f);
	}

	// Authoritative 20Hz position/state synchronization to Rust MMO server
	NetMoveAccum += DeltaTime;
	if (NetMoveAccum >= 0.05f)
	{
		NetMoveAccum = 0.0f;
		if (UGameInstance* GI = GetGameInstance())
		{
			if (UShanheMmoNetSubsystem* Net = GI->GetSubsystem<UShanheMmoNetSubsystem>())
			{
				if (Net->IsConnected())
				{
					const bool bMoving = GetVelocity().SizeSquared2D() > 25.0f;
					const uint8 Flags = bMoving ? 1 : 0;
					Net->SendMoveInput(GetActorLocation(), GetActorRotation().Yaw, Flags);
				}
			}
		}
	}
}

void AShanheOrbitCharacter::SetupPlayerInputComponent(UInputComponent* PlayerInputComponent)
{
	Super::SetupPlayerInputComponent(PlayerInputComponent);
	check(PlayerInputComponent);

	PlayerInputComponent->BindAxis(TEXT("MoveForward"), this, &AShanheOrbitCharacter::MoveForward);
	PlayerInputComponent->BindAxis(TEXT("MoveRight"), this, &AShanheOrbitCharacter::MoveRight);
	PlayerInputComponent->BindAxis(TEXT("Turn"), this, &APawn::AddControllerYawInput);
	PlayerInputComponent->BindAxis(TEXT("LookUp"), this, &APawn::AddControllerPitchInput);
	PlayerInputComponent->BindAxis(TEXT("CameraZoom"), this, &AShanheOrbitCharacter::CameraZoom);

	PlayerInputComponent->BindAction(TEXT("JumpOrQinggong"), IE_Pressed, this, &ACharacter::Jump);
	PlayerInputComponent->BindAction(TEXT("JumpOrQinggong"), IE_Released, this, &ACharacter::StopJumping);
	PlayerInputComponent->BindAction(TEXT("LightAttack"), IE_Pressed, this, &AShanheOrbitCharacter::PerformLightAttack);
	PlayerInputComponent->BindAction(TEXT("DashEvade"), IE_Pressed, this, &AShanheOrbitCharacter::PerformDashEvade);
	PlayerInputComponent->BindAction(TEXT("Skill1_QingfengSlash"), IE_Pressed, this, &AShanheOrbitCharacter::CastSkill1);
	PlayerInputComponent->BindAction(TEXT("Skill2_CanglanThrust"), IE_Pressed, this, &AShanheOrbitCharacter::CastSkill2);
	PlayerInputComponent->BindAction(TEXT("Skill3_ShanheSwordArray"), IE_Pressed, this, &AShanheOrbitCharacter::CastSkill3);
	PlayerInputComponent->BindAction(TEXT("Skill4_BihaiHeal"), IE_Pressed, this, &AShanheOrbitCharacter::CastSkill4);
	PlayerInputComponent->BindAction(TEXT("CameraPresetCycle"), IE_Pressed, this, &AShanheOrbitCharacter::CycleCameraPreset);
	PlayerInputComponent->BindAction(TEXT("CameraResetBehind"), IE_Pressed, this, &AShanheOrbitCharacter::ResetCameraBehind);
	PlayerInputComponent->BindAction(TEXT("ToggleMouseCursor"), IE_Pressed, this, &AShanheOrbitCharacter::ToggleMouseCursor);
}

void AShanheOrbitCharacter::MoveForward(float Value)
{
	if (!Controller || FMath::IsNearlyZero(Value)) return;
	const FRotator YawRot(0.0f, Controller->GetControlRotation().Yaw, 0.0f);
	const FVector Dir = FRotationMatrix(YawRot).GetUnitAxis(EAxis::X);
	AddMovementInput(Dir, Value);
}

void AShanheOrbitCharacter::MoveRight(float Value)
{
	if (!Controller || FMath::IsNearlyZero(Value)) return;
	const FRotator YawRot(0.0f, Controller->GetControlRotation().Yaw, 0.0f);
	const FVector Dir = FRotationMatrix(YawRot).GetUnitAxis(EAxis::Y);
	AddMovementInput(Dir, Value);
}

void AShanheOrbitCharacter::CameraZoom(float Value)
{
	if (FMath::IsNearlyZero(Value)) return;
	TargetArmLength = FMath::Clamp(TargetArmLength - Value * ZoomStep, MinArmLength, MaxArmLength);
}

void AShanheOrbitCharacter::CycleCameraPreset()
{
	static constexpr float Presets[3] = { 260.0f, 420.0f, 680.0f };
	CameraPresetIndex = (CameraPresetIndex + 1) % 3;
	TargetArmLength = Presets[CameraPresetIndex];
}

void AShanheOrbitCharacter::ResetCameraBehind()
{
	if (Controller)
	{
		Controller->SetControlRotation(FRotator(-14.0f, GetActorRotation().Yaw, 0.0f));
	}
}

void AShanheOrbitCharacter::ToggleMouseCursor()
{
	if (APlayerController* PC = Cast<APlayerController>(Controller))
	{
		bCursorUnlocked = !bCursorUnlocked;
		PC->bShowMouseCursor = bCursorUnlocked;
		if (bCursorUnlocked)
		{
			PC->SetInputMode(FInputModeGameAndUI());
		}
		else
		{
			PC->SetInputMode(FInputModeGameOnly());
		}
	}
}

void AShanheOrbitCharacter::PerformLightAttack()
{
	const float Now = GetWorld() ? GetWorld()->GetTimeSeconds() : 0.0f;
	if (Now - LastComboTime > 1.2f)
	{
		ComboStep = 0;
	}
	ComboStep = static_cast<uint8>((ComboStep % 3) + 1);
	LastComboTime = Now;

	if (UGameInstance* GI = GetGameInstance())
	{
		if (UShanheMmoNetSubsystem* Net = GI->GetSubsystem<UShanheMmoNetSubsystem>())
		{
			Net->SendAttackReq(ComboStep, GetActorForwardVector());
		}
	}
}

void AShanheOrbitCharacter::PerformDashEvade()
{
	const FVector LaunchDir = GetLastMovementInputVector().IsNearlyZero()
		? GetActorForwardVector()
		: GetLastMovementInputVector().GetSafeNormal();
	LaunchCharacter(LaunchDir * DashImpulse + FVector(0.0f, 0.0f, 120.0f), true, false);
}

void AShanheOrbitCharacter::CastSkill1() { CastSkillById(1); }
void AShanheOrbitCharacter::CastSkill2() { CastSkillById(2); }
void AShanheOrbitCharacter::CastSkill3() { CastSkillById(3); }
void AShanheOrbitCharacter::CastSkill4() { CastSkillById(4); }

void AShanheOrbitCharacter::CastSkillById(uint8 SkillId)
{
	if (UGameInstance* GI = GetGameInstance())
	{
		if (UShanheMmoNetSubsystem* Net = GI->GetSubsystem<UShanheMmoNetSubsystem>())
		{
			Net->SendSkillReq(SkillId, GetActorForwardVector());
		}
	}
}

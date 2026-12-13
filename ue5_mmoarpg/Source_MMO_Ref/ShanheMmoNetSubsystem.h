// Copyright (c) Shanhe Studio. All Rights Reserved.
// UE 5.9 Authoritative 20Hz MMO Network GameInstanceSubsystem (TCP Binary Client).

#pragma once

#include "CoreMinimal.h"
#include "Subsystems/GameInstanceSubsystem.h"
#include "Tickable.h"
#include "ShanheNetProtocol.h"
#include "ShanheMmoNetSubsystem.generated.h"

class FSocket;

DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanheLoginAck, const FShanheLoginAck&, Ack);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_FourParams(FOnShanheWorldSnapshot, int64, ServerTick, uint8, ZoneId, int32, OnlineTotal, const TArray<FShanheSnapshotEntity>&, Entities);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanheCombatEvent, const FShanheCombatEvent&, Event);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanheBossTelegraph, const FShanheBossTelegraph&, Telegraph);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_FourParams(FOnShanheChatBroadcast, uint8, Channel, int64, SenderId, const FString&, SenderName, const FString&, Text);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FOnShanheSystemNotice, uint8, Kind, const FString&, Text);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_OneParam(FOnShanhePlayerStats, const FShanhePlayerStats&, Stats);
DECLARE_DYNAMIC_MULTICAST_DELEGATE_TwoParams(FOnShanhePong, float, RttMs, int64, ServerTick);

UCLASS()
class SHANHEMMO_API UShanheMmoNetSubsystem : public UGameInstanceSubsystem, public FTickableGameObject
{
	GENERATED_BODY()

public:
	virtual void Initialize(FSubsystemCollectionBase& Collection) override;
	virtual void Deinitialize() override;

	// FTickableGameObject
	virtual void Tick(float DeltaTime) override;
	virtual TStatId GetStatId() const override;
	virtual bool IsTickable() const override { return !IsTemplate() && Socket != nullptr; }
	virtual bool IsTickableInEditor() const override { return false; }

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	bool ConnectAndLogin(const FString& Host = TEXT("127.0.0.1"), int32 Port = 7891, const FString& Account = TEXT("ue5_shenyan"), const FString& DisplayName = TEXT("沈砚"), uint8 AppearanceId = 0);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void Disconnect();

	UFUNCTION(BlueprintPure, Category = "Shanhe|MMO")
	bool IsConnected() const { return bConnected; }

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendMoveInput(const FVector& LocationCm, float YawDeg, uint8 StateFlags);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendAttackReq(uint8 ComboStep, const FVector& ForwardDir);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendSkillReq(uint8 SkillId, const FVector& ForwardDir);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendChat(uint8 Channel, const FString& Text);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendZoneTransfer(uint8 ZoneId);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendPartyReq(uint8 Action, int32 PartyId);

	UFUNCTION(BlueprintCallable, Category = "Shanhe|MMO")
	void SendPing();

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheLoginAck OnLoginAck;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheWorldSnapshot OnWorldSnapshot;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheCombatEvent OnCombatEvent;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheBossTelegraph OnBossTelegraph;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheChatBroadcast OnChatBroadcast;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanheSystemNotice OnSystemNotice;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanhePlayerStats OnPlayerStats;

	UPROPERTY(BlueprintAssignable, Category = "Shanhe|MMO")
	FOnShanhePong OnPong;

private:
	bool SendRawFrame(const TArray<uint8>& Frame);
	void PumpReceiveBuffer();
	void DispatchServerBody(const uint8* Body, int32 BodyLen);

	FSocket* Socket = nullptr;
	bool bConnected = false;
	uint32 MoveSeq = 0;
	int64 LocalEntityId = 0;
	TArray<uint8> RecvAccum;
};

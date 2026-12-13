// Copyright (c) Shanhe Studio. All Rights Reserved.

#include "ShanheMmoNetSubsystem.h"
#include "Sockets.h"
#include "SocketSubsystem.h"
#include "Interfaces/IPv4/IPv4Address.h"
#include "Common/TcpSocketBuilder.h"

void UShanheMmoNetSubsystem::Initialize(FSubsystemCollectionBase& Collection)
{
	Super::Initialize(Collection);
	RecvAccum.Reserve(8192);
}

void UShanheMmoNetSubsystem::Deinitialize()
{
	Disconnect();
	Super::Deinitialize();
}

TStatId UShanheMmoNetSubsystem::GetStatId() const
{
	RETURN_QUICK_DECLARE_CYCLE_STAT(UShanheMmoNetSubsystem, STATGROUP_Tickables);
}

bool UShanheMmoNetSubsystem::ConnectAndLogin(const FString& Host, int32 Port, const FString& Account, const FString& DisplayName, uint8 AppearanceId)
{
	Disconnect();

	ISocketSubsystem* SocketSubsys = ISocketSubsystem::Get(PLATFORM_SOCKETSUBSYSTEM);
	if (!SocketSubsys)
	{
		return false;
	}

	TSharedRef<FInternetAddr> Addr = SocketSubsys->CreateInternetAddr();
	bool bIsValidIp = false;
	Addr->SetIp(*Host, bIsValidIp);
	if (!bIsValidIp)
	{
		FAddressInfoResult Res = SocketSubsys->GetAddressInfo(*Host, nullptr, EAddressInfoFlags::Default, NAME_None);
		if (Res.Results.Num() == 0)
		{
			return false;
		}
		Addr = Res.Results[0].Address;
	}
	Addr->SetPort(Port);

	Socket = SocketSubsys->CreateSocket(NAME_Stream, TEXT("ShanheMmoTcp"), false);
	if (!Socket)
	{
		return false;
	}

	Socket->SetNoDelay(true);
	if (!Socket->Connect(*Addr))
	{
		Disconnect();
		return false;
	}

	Socket->SetNonBlocking(true);
	bConnected = true;
	MoveSeq = 0;
	RecvAccum.Reset();

	FShanheBinWriter W(ShanheNetOp::LoginReq);
	W.WriteString(Account);
	W.WriteString(DisplayName);
	W.WriteU8(AppearanceId);
	return SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::Disconnect()
{
	bConnected = false;
	LocalEntityId = 0;
	RecvAccum.Reset();
	if (Socket)
	{
		Socket->Close();
		if (ISocketSubsystem* SocketSubsys = ISocketSubsystem::Get(PLATFORM_SOCKETSUBSYSTEM))
		{
			SocketSubsys->DestroySocket(Socket);
		}
		Socket = nullptr;
	}
}

bool UShanheMmoNetSubsystem::SendRawFrame(const TArray<uint8>& Frame)
{
	if (!Socket || !bConnected || Frame.Num() == 0)
	{
		return false;
	}
	int32 BytesSent = 0;
	return Socket->Send(Frame.GetData(), Frame.Num(), BytesSent) && BytesSent == Frame.Num();
}

void UShanheMmoNetSubsystem::SendMoveInput(const FVector& LocationCm, float YawDeg, uint8 StateFlags)
{
	float Sx = 0.0f, Sy = 0.0f, Sz = 0.0f;
	ShanheNetOp::UnrealCmToServerMeters(LocationCm, Sx, Sy, Sz);

	FShanheBinWriter W(ShanheNetOp::MoveInput);
	W.WriteU32(++MoveSeq);
	W.WriteF32(Sx);
	W.WriteF32(Sy);
	W.WriteF32(Sz);
	W.WriteF32(YawDeg);
	W.WriteU8(StateFlags);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendAttackReq(uint8 ComboStep, const FVector& ForwardDir)
{
	FShanheBinWriter W(ShanheNetOp::AttackReq);
	W.WriteU8(ComboStep);
	W.WriteF32(ForwardDir.X);
	W.WriteF32(ForwardDir.Y);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendSkillReq(uint8 SkillId, const FVector& ForwardDir)
{
	FShanheBinWriter W(ShanheNetOp::SkillReq);
	W.WriteU8(SkillId);
	W.WriteF32(ForwardDir.X);
	W.WriteF32(ForwardDir.Y);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendChat(uint8 Channel, const FString& Text)
{
	FShanheBinWriter W(ShanheNetOp::ChatSend);
	W.WriteU8(Channel);
	W.WriteString(Text);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendZoneTransfer(uint8 ZoneId)
{
	FShanheBinWriter W(ShanheNetOp::ZoneTransfer);
	W.WriteU8(ZoneId);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendPartyReq(uint8 Action, int32 PartyId)
{
	FShanheBinWriter W(ShanheNetOp::PartyReq);
	W.WriteU8(Action);
	W.WriteU32(static_cast<uint32>(FMath::Max(0, PartyId)));
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::SendPing()
{
	const uint64 NowMs = static_cast<uint64>(FPlatformTime::Seconds() * 1000.0);
	FShanheBinWriter W(ShanheNetOp::Ping);
	W.WriteU64(NowMs);
	SendRawFrame(W.Finish());
}

void UShanheMmoNetSubsystem::Tick(float DeltaTime)
{
	if (!Socket || !bConnected)
	{
		return;
	}
	PumpReceiveBuffer();
}

void UShanheMmoNetSubsystem::PumpReceiveBuffer()
{
	uint32 Pending = 0;
	while (Socket && Socket->HasPendingData(Pending) && Pending > 0)
	{
		const int32 OldLen = RecvAccum.Num();
		const int32 ToRead = FMath::Min<int32>(static_cast<int32>(Pending), 16384);
		RecvAccum.AddUninitialized(ToRead);
		int32 BytesRead = 0;
		if (!Socket->Recv(RecvAccum.GetData() + OldLen, ToRead, BytesRead) || BytesRead <= 0)
		{
			RecvAccum.SetNum(OldLen);
			break;
		}
		RecvAccum.SetNum(OldLen + BytesRead);
	}

	int32 Offset = 0;
	while (RecvAccum.Num() - Offset >= 4)
	{
		const uint8* P = RecvAccum.GetData() + Offset;
		const uint32 BodyLen = static_cast<uint32>(P[0])
			| (static_cast<uint32>(P[1]) << 8)
			| (static_cast<uint32>(P[2]) << 16)
			| (static_cast<uint32>(P[3]) << 24);

		if (BodyLen < 2 || BodyLen > ShanheNetOp::MaxFrameBytes)
		{
			Disconnect();
			return;
		}
		if (RecvAccum.Num() - Offset < static_cast<int32>(4 + BodyLen))
		{
			break;
		}
		DispatchServerBody(P + 4, static_cast<int32>(BodyLen));
		Offset += static_cast<int32>(4 + BodyLen);
	}

	if (Offset > 0)
	{
		RecvAccum.RemoveAt(0, Offset, EAllowShrinking::No);
	}
}

void UShanheMmoNetSubsystem::DispatchServerBody(const uint8* Body, int32 BodyLen)
{
	FShanheBinReader R(Body, BodyLen);
	uint16 Opcode = 0;
	if (!R.ReadU16(Opcode))
	{
		return;
	}

	switch (Opcode)
	{
	case ShanheNetOp::LoginAck:
	{
		uint8 OkByte = 0, ZoneId = 0;
		uint64 EntId = 0, TickVal = 0;
		uint16 Level = 1;
		uint32 Cult = 0, Gold = 0;
		float X = 0.0f, Y = 0.0f, Z = 0.0f;
		FShanheLoginAck Ack;
		if (R.ReadU8(OkByte) && R.ReadU64(EntId) && R.ReadU8(ZoneId) && R.ReadU64(TickVal)
			&& R.ReadI32(Ack.Hp) && R.ReadI32(Ack.MaxHp) && R.ReadI32(Ack.Qi) && R.ReadI32(Ack.MaxQi)
			&& R.ReadU16(Level) && R.ReadU32(Cult) && R.ReadU32(Gold)
			&& R.ReadF32(X) && R.ReadF32(Y) && R.ReadF32(Z) && R.ReadString(Ack.Message))
		{
			Ack.bOk = (OkByte != 0);
			Ack.EntityId = static_cast<int64>(EntId);
			Ack.ZoneId = ZoneId;
			Ack.ServerTick = static_cast<int64>(TickVal);
			Ack.Level = Level;
			Ack.Cultivation = static_cast<int32>(Cult);
			Ack.Gold = static_cast<int32>(Gold);
			Ack.SpawnLocationCm = ShanheNetOp::ServerMetersToUnrealCm(X, Y, Z);
			LocalEntityId = Ack.EntityId;
			OnLoginAck.Broadcast(Ack);
		}
		break;
	}
	case ShanheNetOp::WorldSnapshot:
	{
		uint64 TickVal = 0;
		uint8 ZoneId = 0;
		uint16 OnlineTotal = 0, Count = 0;
		if (!R.ReadU64(TickVal) || !R.ReadU8(ZoneId) || !R.ReadU16(OnlineTotal) || !R.ReadU16(Count))
		{
			return;
		}
		TArray<FShanheSnapshotEntity> Entities;
		Entities.Reserve(FMath::Min<int32>(Count, 512));
		for (uint16 i = 0; i < Count; ++i)
		{
			uint64 EntId = 0;
			uint16 Lvl = 1;
			uint32 PartyId = 0;
			float X = 0.0f, Y = 0.0f, Z = 0.0f;
			FShanheSnapshotEntity E;
			if (!R.ReadU64(EntId) || !R.ReadU8(E.Kind) || !R.ReadU8(E.AppearanceId)
				|| !R.ReadF32(X) || !R.ReadF32(Y) || !R.ReadF32(Z) || !R.ReadF32(E.YawDeg)
				|| !R.ReadI32(E.Hp) || !R.ReadI32(E.MaxHp) || !R.ReadI32(E.Qi) || !R.ReadI32(E.MaxQi)
				|| !R.ReadU16(Lvl) || !R.ReadU8(E.StateFlags) || !R.ReadU32(PartyId) || !R.ReadString(E.Name))
			{
				break;
			}
			E.EntityId = static_cast<int64>(EntId);
			E.LocationCm = ShanheNetOp::ServerMetersToUnrealCm(X, Y, Z);
			E.Level = Lvl;
			E.PartyId = static_cast<int32>(PartyId);
			Entities.Add(MoveTemp(E));
		}
		OnWorldSnapshot.Broadcast(static_cast<int64>(TickVal), ZoneId, OnlineTotal, Entities);
		break;
	}
	case ShanheNetOp::CombatEvent:
	{
		uint64 AtkId = 0, TgtId = 0;
		uint8 Crit = 0, Dodge = 0;
		FShanheCombatEvent Ev;
		if (R.ReadU64(AtkId) && R.ReadU64(TgtId) && R.ReadU8(Ev.SkillId) && R.ReadI32(Ev.Amount)
			&& R.ReadU8(Crit) && R.ReadU8(Dodge) && R.ReadI32(Ev.TargetHpAfter) && R.ReadI32(Ev.TargetMaxHp))
		{
			Ev.AttackerId = static_cast<int64>(AtkId);
			Ev.TargetId = static_cast<int64>(TgtId);
			Ev.bIsCrit = (Crit != 0);
			Ev.bIsDodged = (Dodge != 0);
			OnCombatEvent.Broadcast(Ev);
		}
		break;
	}
	case ShanheNetOp::BossTelegraph:
	{
		uint64 BossId = 0;
		float X = 0.0f, Z = 0.0f, RadiusM = 0.0f;
		uint16 CastMs = 0;
		FShanheBossTelegraph Tel;
		if (R.ReadU64(BossId) && R.ReadU8(Tel.Shape) && R.ReadF32(X) && R.ReadF32(Z)
			&& R.ReadF32(RadiusM) && R.ReadF32(Tel.YawDeg) && R.ReadU16(CastMs))
		{
			Tel.BossId = static_cast<int64>(BossId);
			Tel.CenterCm = ShanheNetOp::ServerMetersToUnrealCm(X, 0.0f, Z);
			Tel.RadiusCm = RadiusM * 100.0f;
			Tel.CastMs = CastMs;
			OnBossTelegraph.Broadcast(Tel);
		}
		break;
	}
	case ShanheNetOp::ChatBroadcast:
	{
		uint8 Channel = 0;
		uint64 SenderId = 0;
		FString SenderName, Text;
		if (R.ReadU8(Channel) && R.ReadU64(SenderId) && R.ReadString(SenderName) && R.ReadString(Text))
		{
			OnChatBroadcast.Broadcast(Channel, static_cast<int64>(SenderId), SenderName, Text);
		}
		break;
	}
	case ShanheNetOp::SystemNotice:
	{
		uint8 Kind = 0;
		FString Text;
		if (R.ReadU8(Kind) && R.ReadString(Text))
		{
			OnSystemNotice.Broadcast(Kind, Text);
		}
		break;
	}
	case ShanheNetOp::PlayerStats:
	{
		uint64 EntId = 0;
		uint16 Lvl = 1;
		uint32 Cult = 0, Gold = 0, PartyId = 0;
		FShanhePlayerStats St;
		if (R.ReadU64(EntId) && R.ReadI32(St.Hp) && R.ReadI32(St.MaxHp) && R.ReadI32(St.Qi) && R.ReadI32(St.MaxQi)
			&& R.ReadU16(Lvl) && R.ReadU32(Cult) && R.ReadU32(Gold) && R.ReadU32(PartyId) && R.ReadU8(St.ZoneId))
		{
			St.EntityId = static_cast<int64>(EntId);
			St.Level = Lvl;
			St.Cultivation = static_cast<int32>(Cult);
			St.Gold = static_cast<int32>(Gold);
			St.PartyId = static_cast<int32>(PartyId);
			OnPlayerStats.Broadcast(St);
		}
		break;
	}
	case ShanheNetOp::Pong:
	{
		uint64 ClientMs = 0, ServerTick = 0;
		if (R.ReadU64(ClientMs) && R.ReadU64(ServerTick))
		{
			const double NowMs = FPlatformTime::Seconds() * 1000.0;
			OnPong.Broadcast(static_cast<float>(NowMs - static_cast<double>(ClientMs)), static_cast<int64>(ServerTick));
		}
		break;
	}
	default:
		break;
	}
}

// Copyright (c) Shanhe Studio. All Rights Reserved.
// Reference UE 5.9 C++ Wire Protocol matching `unity_mmoarpg/server_rust/src/protocol.rs` 1:1.
// Frame format: [uint32 BodyLenLE][uint16 OpcodeLE][Payload...], BodyLen = 2 + Payload.Num().

#pragma once

#include "CoreMinimal.h"
#include "ShanheNetProtocol.generated.h"

namespace ShanheNetOp
{
	static constexpr uint32 MaxFrameBytes = 65536;
	static constexpr uint16 MaxStrBytes   = 256;

	// Client -> Server
	static constexpr uint16 LoginReq      = 0x0001;
	static constexpr uint16 MoveInput     = 0x0002;
	static constexpr uint16 AttackReq     = 0x0003;
	static constexpr uint16 SkillReq      = 0x0004;
	static constexpr uint16 ChatSend      = 0x0005;
	static constexpr uint16 ZoneTransfer  = 0x0006;
	static constexpr uint16 PartyReq      = 0x0007;
	static constexpr uint16 Ping          = 0x0008;

	// Server -> Client
	static constexpr uint16 LoginAck      = 0x0101;
	static constexpr uint16 WorldSnapshot = 0x0102;
	static constexpr uint16 CombatEvent   = 0x0103;
	static constexpr uint16 BossTelegraph = 0x0104;
	static constexpr uint16 ChatBroadcast = 0x0105;
	static constexpr uint16 SystemNotice  = 0x0106;
	static constexpr uint16 PlayerStats   = 0x0107;
	static constexpr uint16 Pong          = 0x0108;

	/** Convert Rust server meters (X, Y-up, Z) to Unreal centimeters (X, Y=Z, Z=Y-up). */
	FORCEINLINE FVector ServerMetersToUnrealCm(float X, float Y, float Z)
	{
		return FVector(X * 100.0f, Z * 100.0f, Y * 100.0f);
	}

	/** Convert Unreal centimeters (X, Y, Z-up) to Rust server meters (X, Y=Z-up, Z=Y). */
	FORCEINLINE void UnrealCmToServerMeters(const FVector& Loc, float& OutX, float& OutY, float& OutZ)
	{
		OutX = Loc.X * 0.01f;
		OutY = Loc.Z * 0.01f;
		OutZ = Loc.Y * 0.01f;
	}
}

USTRUCT(BlueprintType)
struct FShanheSnapshotEntity
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 EntityId = 0;

	/** 0 = Player, 1 = Monster, 2 = WorldBoss */
	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 Kind = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 AppearanceId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	FVector LocationCm = FVector::ZeroVector;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	float YawDeg = 0.0f;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Hp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxHp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Qi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxQi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Level = 1;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 StateFlags = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 PartyId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	FString Name;
};

USTRUCT(BlueprintType)
struct FShanheLoginAck
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	bool bOk = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 EntityId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 ZoneId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 ServerTick = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Hp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxHp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Qi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxQi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Level = 1;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Cultivation = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Gold = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	FVector SpawnLocationCm = FVector::ZeroVector;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	FString Message;
};

USTRUCT(BlueprintType)
struct FShanheCombatEvent
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 AttackerId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 TargetId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 SkillId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Amount = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	bool bIsCrit = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	bool bIsDodged = false;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 TargetHpAfter = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 TargetMaxHp = 0;
};

USTRUCT(BlueprintType)
struct FShanheBossTelegraph
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 BossId = 0;

	/** 0 = Circle, 1 = Cone */
	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 Shape = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	FVector CenterCm = FVector::ZeroVector;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	float RadiusCm = 0.0f;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	float YawDeg = 0.0f;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 CastMs = 0;
};

USTRUCT(BlueprintType)
struct FShanhePlayerStats
{
	GENERATED_BODY()

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int64 EntityId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Hp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxHp = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Qi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 MaxQi = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Level = 1;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Cultivation = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 Gold = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	int32 PartyId = 0;

	UPROPERTY(BlueprintReadOnly, Category = "Shanhe|MMO")
	uint8 ZoneId = 0;
};

class FShanheBinWriter
{
public:
	explicit FShanheBinWriter(uint16 Opcode)
	{
		Buf.Reserve(64);
		Buf.AddZeroed(4); // Body length placeholder
		WriteU16(Opcode);
	}

	void WriteU8(uint8 V) { Buf.Add(V); }

	void WriteU16(uint16 V)
	{
		Buf.Add(static_cast<uint8>(V & 0xFF));
		Buf.Add(static_cast<uint8>((V >> 8) & 0xFF));
	}

	void WriteU32(uint32 V)
	{
		for (int32 i = 0; i < 4; ++i)
		{
			Buf.Add(static_cast<uint8>((V >> (i * 8)) & 0xFF));
		}
	}

	void WriteU64(uint64 V)
	{
		for (int32 i = 0; i < 8; ++i)
		{
			Buf.Add(static_cast<uint8>((V >> (i * 8)) & 0xFF));
		}
	}

	void WriteF32(float V)
	{
		const float Clean = FMath::IsFinite(V) ? V : 0.0f;
		uint32 Bits = 0;
		FMemory::Memcpy(&Bits, &Clean, sizeof(uint32));
		WriteU32(Bits);
	}

	void WriteString(const FString& Str)
	{
		FTCHARToUTF8 Utf8(*Str);
		const int32 RawLen = FMath::Min<int32>(Utf8.Length(), ShanheNetOp::MaxStrBytes);
		WriteU16(static_cast<uint16>(RawLen));
		if (RawLen > 0)
		{
			const int32 Offset = Buf.AddUninitialized(RawLen);
			FMemory::Memcpy(Buf.GetData() + Offset, Utf8.Get(), RawLen);
		}
	}

	TArray<uint8> Finish()
	{
		const uint32 BodyLen = static_cast<uint32>(Buf.Num() - 4);
		Buf[0] = static_cast<uint8>(BodyLen & 0xFF);
		Buf[1] = static_cast<uint8>((BodyLen >> 8) & 0xFF);
		Buf[2] = static_cast<uint8>((BodyLen >> 16) & 0xFF);
		Buf[3] = static_cast<uint8>((BodyLen >> 24) & 0xFF);
		return MoveTemp(Buf);
	}

private:
	TArray<uint8> Buf;
};

class FShanheBinReader
{
public:
	FShanheBinReader(const uint8* InData, int32 InLen) : Data(InData), Len(InLen), Pos(0) {}

	bool ReadU8(uint8& Out)
	{
		if (Pos + 1 > Len) return false;
		Out = Data[Pos++];
		return true;
	}

	bool ReadU16(uint16& Out)
	{
		if (Pos + 2 > Len) return false;
		Out = static_cast<uint16>(Data[Pos]) | (static_cast<uint16>(Data[Pos + 1]) << 8);
		Pos += 2;
		return true;
	}

	bool ReadU32(uint32& Out)
	{
		if (Pos + 4 > Len) return false;
		Out = static_cast<uint32>(Data[Pos])
			| (static_cast<uint32>(Data[Pos + 1]) << 8)
			| (static_cast<uint32>(Data[Pos + 2]) << 16)
			| (static_cast<uint32>(Data[Pos + 3]) << 24);
		Pos += 4;
		return true;
	}

	bool ReadI32(int32& Out)
	{
		uint32 Raw = 0;
		if (!ReadU32(Raw)) return false;
		Out = static_cast<int32>(Raw);
		return true;
	}

	bool ReadU64(uint64& Out)
	{
		if (Pos + 8 > Len) return false;
		Out = 0;
		for (int32 i = 0; i < 8; ++i)
		{
			Out |= (static_cast<uint64>(Data[Pos + i]) << (i * 8));
		}
		Pos += 8;
		return true;
	}

	bool ReadF32(float& Out)
	{
		uint32 Bits = 0;
		if (!ReadU32(Bits)) return false;
		float Val = 0.0f;
		FMemory::Memcpy(&Val, &Bits, sizeof(float));
		if (!FMath::IsFinite(Val)) return false;
		Out = Val;
		return true;
	}

	bool ReadString(FString& Out)
	{
		uint16 StrLen = 0;
		if (!ReadU16(StrLen) || StrLen > ShanheNetOp::MaxStrBytes || Pos + StrLen > Len)
		{
			return false;
		}
		FUTF8ToTCHAR Conv(reinterpret_cast<const ANSICHAR*>(Data + Pos), StrLen);
		Out = FString(Conv.Length(), Conv.Get());
		Pos += StrLen;
		return true;
	}

private:
	const uint8* Data = nullptr;
	int32 Len = 0;
	int32 Pos = 0;
};

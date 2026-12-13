// Exact Little-Endian binary wire protocol shared 1:1 with Rust `server_rust/src/protocol.rs`.
// Frame format: [uint32 bodyLenLE][uint16 opcodeLE][payload...]
// Pure .NET (zero UnityEngine dependency) so it can be unit/wire-tested standalone or inside Unity 6.

using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace ShanheMMO.Net
{
    public static class Opcodes
    {
        public const int MaxFrameBytes = 65536;
        public const int MaxStrBytes = 256;

        // Client -> Server
        public const ushort LoginReq = 0x0001;
        public const ushort MoveInput = 0x0002;
        public const ushort AttackReq = 0x0003;
        public const ushort SkillReq = 0x0004;
        public const ushort ChatSend = 0x0005;
        public const ushort ZoneTransfer = 0x0006;
        public const ushort PartyReq = 0x0007;
        public const ushort Ping = 0x0008;

        // Server -> Client
        public const ushort LoginAck = 0x0101;
        public const ushort WorldSnapshot = 0x0102;
        public const ushort CombatEvent = 0x0103;
        public const ushort BossTelegraph = 0x0104;
        public const ushort ChatBroadcast = 0x0105;
        public const ushort SystemNotice = 0x0106;
        public const ushort PlayerStats = 0x0107;
        public const ushort Pong = 0x0108;
    }

    public struct SnapshotEntity
    {
        public ulong EntityId;
        public byte Kind; // 0=player, 1=monster, 2=world_boss
        public byte AppearanceId;
        public float X;
        public float Y;
        public float Z;
        public float YawDeg;
        public int Hp;
        public int MaxHp;
        public int Qi;
        public int MaxQi;
        public ushort Level;
        public byte StateFlags;
        public uint PartyId;
        public string Name;
    }

    public struct LoginAckMsg
    {
        public bool Ok;
        public ulong EntityId;
        public byte ZoneId;
        public ulong ServerTick;
        public int Hp;
        public int MaxHp;
        public int Qi;
        public int MaxQi;
        public ushort Level;
        public uint Cultivation;
        public uint Gold;
        public float X;
        public float Y;
        public float Z;
        public string Message;
    }

    public struct WorldSnapshotMsg
    {
        public ulong ServerTick;
        public byte ZoneId;
        public ushort OnlineTotal;
        public List<SnapshotEntity> Entities;
    }

    public struct CombatEventMsg
    {
        public ulong AttackerId;
        public ulong TargetId;
        public byte SkillId;
        public int Amount; // >0 damage, <0 heal
        public bool IsCrit;
        public bool IsDodged;
        public int TargetHpAfter;
        public int TargetMaxHp;
    }

    public struct BossTelegraphMsg
    {
        public ulong BossId;
        public byte Shape; // 0=circle, 1=cone
        public float X;
        public float Z;
        public float Radius;
        public float YawDeg;
        public ushort CastMs;
    }

    public struct ChatBroadcastMsg
    {
        public byte Channel; // 0=world, 1=zone, 2=party
        public ulong SenderId;
        public string SenderName;
        public string Text;
    }

    public struct SystemNoticeMsg
    {
        public byte Kind;
        public string Text;
    }

    public struct PlayerStatsMsg
    {
        public ulong EntityId;
        public int Hp;
        public int MaxHp;
        public int Qi;
        public int MaxQi;
        public ushort Level;
        public uint Cultivation;
        public uint Gold;
        public uint PartyId;
        public byte ZoneId;
    }

    public struct PongMsg
    {
        public ulong ClientTimeMs;
        public ulong ServerTick;
    }

    public sealed class DecodedServerPacket
    {
        public ushort Opcode;
        public LoginAckMsg LoginAck;
        public WorldSnapshotMsg Snapshot;
        public CombatEventMsg CombatEvent;
        public BossTelegraphMsg BossTelegraph;
        public ChatBroadcastMsg Chat;
        public SystemNoticeMsg Notice;
        public PlayerStatsMsg Stats;
        public PongMsg Pong;
    }

    public static class NetCodec
    {
        private static float CleanFloat(float v)
        {
            return (float.IsNaN(v) || float.IsInfinity(v)) ? 0f : v;
        }

        private static void WriteUtf8(BinaryWriter bw, string text)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(text ?? string.Empty);
            int take = Math.Min(bytes.Length, Opcodes.MaxStrBytes);
            // Ensure we never split a multi-byte UTF-8 sequence
            while (take > 0 && (bytes[take - 1] & 0xC0) == 0x80 && take < bytes.Length && (bytes[take] & 0xC0) == 0x80)
            {
                take--;
            }
            bw.Write((ushort)take);
            if (take > 0) bw.Write(bytes, 0, take);
        }

        private static string ReadUtf8(BinaryReader br)
        {
            ushort len = br.ReadUInt16();
            if (len > Opcodes.MaxStrBytes) throw new InvalidDataException("string exceeds MaxStrBytes");
            if (len == 0) return string.Empty;
            byte[] bytes = br.ReadBytes(len);
            if (bytes.Length != len) throw new EndOfStreamException();
            return Encoding.UTF8.GetString(bytes);
        }

        private static byte[] BuildFrame(ushort opcode, Action<BinaryWriter> writePayload)
        {
            using (var ms = new MemoryStream(64))
            using (var bw = new BinaryWriter(ms, Encoding.UTF8))
            {
                bw.Write(0u);
                bw.Write(opcode);
                writePayload(bw);
                bw.Flush();
                byte[] buf = ms.ToArray();
                uint bodyLen = (uint)(buf.Length - 4);
                buf[0] = (byte)(bodyLen & 0xFF);
                buf[1] = (byte)((bodyLen >> 8) & 0xFF);
                buf[2] = (byte)((bodyLen >> 16) & 0xFF);
                buf[3] = (byte)((bodyLen >> 24) & 0xFF);
                return buf;
            }
        }

        public static byte[] EncodeLoginReq(string account, string displayName, byte appearanceId)
        {
            return BuildFrame(Opcodes.LoginReq, bw =>
            {
                WriteUtf8(bw, account);
                WriteUtf8(bw, displayName);
                bw.Write(appearanceId);
            });
        }

        public static byte[] EncodeMoveInput(uint seq, float x, float y, float z, float yawDeg, byte stateFlags)
        {
            return BuildFrame(Opcodes.MoveInput, bw =>
            {
                bw.Write(seq);
                bw.Write(CleanFloat(x));
                bw.Write(CleanFloat(y));
                bw.Write(CleanFloat(z));
                bw.Write(CleanFloat(yawDeg));
                bw.Write(stateFlags);
            });
        }

        public static byte[] EncodeAttackReq(byte comboStep, float dirX, float dirZ)
        {
            return BuildFrame(Opcodes.AttackReq, bw =>
            {
                bw.Write(comboStep);
                bw.Write(CleanFloat(dirX));
                bw.Write(CleanFloat(dirZ));
            });
        }

        public static byte[] EncodeSkillReq(byte skillId, float dirX, float dirZ)
        {
            return BuildFrame(Opcodes.SkillReq, bw =>
            {
                bw.Write(skillId);
                bw.Write(CleanFloat(dirX));
                bw.Write(CleanFloat(dirZ));
            });
        }

        public static byte[] EncodeChatSend(byte channel, string text)
        {
            return BuildFrame(Opcodes.ChatSend, bw =>
            {
                bw.Write(channel);
                WriteUtf8(bw, text);
            });
        }

        public static byte[] EncodeZoneTransfer(byte zoneId)
        {
            return BuildFrame(Opcodes.ZoneTransfer, bw => bw.Write(zoneId));
        }

        public static byte[] EncodePartyReq(byte action, uint partyId)
        {
            return BuildFrame(Opcodes.PartyReq, bw =>
            {
                bw.Write(action);
                bw.Write(partyId);
            });
        }

        public static byte[] EncodePing(ulong clientTimeMs)
        {
            return BuildFrame(Opcodes.Ping, bw => bw.Write(clientTimeMs));
        }

        public static DecodedServerPacket DecodeServerBody(byte[] body)
        {
            using (var ms = new MemoryStream(body, false))
            using (var br = new BinaryReader(ms, Encoding.UTF8))
            {
                ushort op = br.ReadUInt16();
                var pkt = new DecodedServerPacket { Opcode = op };
                switch (op)
                {
                    case Opcodes.LoginAck:
                        pkt.LoginAck = new LoginAckMsg
                        {
                            Ok = br.ReadByte() != 0,
                            EntityId = br.ReadUInt64(),
                            ZoneId = br.ReadByte(),
                            ServerTick = br.ReadUInt64(),
                            Hp = br.ReadInt32(),
                            MaxHp = br.ReadInt32(),
                            Qi = br.ReadInt32(),
                            MaxQi = br.ReadInt32(),
                            Level = br.ReadUInt16(),
                            Cultivation = br.ReadUInt32(),
                            Gold = br.ReadUInt32(),
                            X = br.ReadSingle(),
                            Y = br.ReadSingle(),
                            Z = br.ReadSingle(),
                            Message = ReadUtf8(br)
                        };
                        break;

                    case Opcodes.WorldSnapshot:
                        ulong tick = br.ReadUInt64();
                        byte zid = br.ReadByte();
                        ushort online = br.ReadUInt16();
                        ushort cnt = br.ReadUInt16();
                        var list = new List<SnapshotEntity>(cnt);
                        for (int i = 0; i < cnt; i++)
                        {
                            list.Add(new SnapshotEntity
                            {
                                EntityId = br.ReadUInt64(),
                                Kind = br.ReadByte(),
                                AppearanceId = br.ReadByte(),
                                X = br.ReadSingle(),
                                Y = br.ReadSingle(),
                                Z = br.ReadSingle(),
                                YawDeg = br.ReadSingle(),
                                Hp = br.ReadInt32(),
                                MaxHp = br.ReadInt32(),
                                Qi = br.ReadInt32(),
                                MaxQi = br.ReadInt32(),
                                Level = br.ReadUInt16(),
                                StateFlags = br.ReadByte(),
                                PartyId = br.ReadUInt32(),
                                Name = ReadUtf8(br)
                            });
                        }
                        pkt.Snapshot = new WorldSnapshotMsg
                        {
                            ServerTick = tick,
                            ZoneId = zid,
                            OnlineTotal = online,
                            Entities = list
                        };
                        break;

                    case Opcodes.CombatEvent:
                        pkt.CombatEvent = new CombatEventMsg
                        {
                            AttackerId = br.ReadUInt64(),
                            TargetId = br.ReadUInt64(),
                            SkillId = br.ReadByte(),
                            Amount = br.ReadInt32(),
                            IsCrit = br.ReadByte() != 0,
                            IsDodged = br.ReadByte() != 0,
                            TargetHpAfter = br.ReadInt32(),
                            TargetMaxHp = br.ReadInt32()
                        };
                        break;

                    case Opcodes.BossTelegraph:
                        pkt.BossTelegraph = new BossTelegraphMsg
                        {
                            BossId = br.ReadUInt64(),
                            Shape = br.ReadByte(),
                            X = br.ReadSingle(),
                            Z = br.ReadSingle(),
                            Radius = br.ReadSingle(),
                            YawDeg = br.ReadSingle(),
                            CastMs = br.ReadUInt16()
                        };
                        break;

                    case Opcodes.ChatBroadcast:
                        pkt.Chat = new ChatBroadcastMsg
                        {
                            Channel = br.ReadByte(),
                            SenderId = br.ReadUInt64(),
                            SenderName = ReadUtf8(br),
                            Text = ReadUtf8(br)
                        };
                        break;

                    case Opcodes.SystemNotice:
                        pkt.Notice = new SystemNoticeMsg
                        {
                            Kind = br.ReadByte(),
                            Text = ReadUtf8(br)
                        };
                        break;

                    case Opcodes.PlayerStats:
                        pkt.Stats = new PlayerStatsMsg
                        {
                            EntityId = br.ReadUInt64(),
                            Hp = br.ReadInt32(),
                            MaxHp = br.ReadInt32(),
                            Qi = br.ReadInt32(),
                            MaxQi = br.ReadInt32(),
                            Level = br.ReadUInt16(),
                            Cultivation = br.ReadUInt32(),
                            Gold = br.ReadUInt32(),
                            PartyId = br.ReadUInt32(),
                            ZoneId = br.ReadByte()
                        };
                        break;

                    case Opcodes.Pong:
                        pkt.Pong = new PongMsg
                        {
                            ClientTimeMs = br.ReadUInt64(),
                            ServerTick = br.ReadUInt64()
                        };
                        break;

                    default:
                        throw new InvalidDataException("Unknown server opcode: 0x" + op.ToString("X4"));
                }
                return pkt;
            }
        }

        public static byte[] ReadFrameExact(Stream stream)
        {
            byte[] hdr = ReadExact(stream, 4);
            if (hdr == null) return null;
            int len = BitConverter.ToInt32(hdr, 0);
            if (len < 2 || len > Opcodes.MaxFrameBytes)
                throw new InvalidDataException("Invalid frame length: " + len);
            return ReadExact(stream, len);
        }

        private static byte[] ReadExact(Stream stream, int count)
        {
            byte[] buf = new byte[count];
            int offset = 0;
            while (offset < count)
            {
                int n = stream.Read(buf, offset, count - offset);
                if (n <= 0) return null;
                offset += n;
            }
            return buf;
        }
    }
}

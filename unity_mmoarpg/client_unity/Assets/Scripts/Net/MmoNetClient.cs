using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net.Sockets;
using System.Threading;
using UnityEngine;

namespace ShanheMMO.Net
{
    /// <summary>
    /// Non-blocking Unity 6 TCP client for the authoritative Rust MMOARPG server.
    /// Background reader/writer threads push decoded frames onto a lock-free queue dispatched on Unity's main thread.
    /// </summary>
    public sealed class MmoNetClient : MonoBehaviour
    {
        public event Action<LoginAckMsg> OnLoginAck;
        public event Action<WorldSnapshotMsg> OnWorldSnapshot;
        public event Action<CombatEventMsg> OnCombatEvent;
        public event Action<BossTelegraphMsg> OnBossTelegraph;
        public event Action<ChatBroadcastMsg> OnChatBroadcast;
        public event Action<SystemNoticeMsg> OnSystemNotice;
        public event Action<PlayerStatsMsg> OnPlayerStats;
        public event Action<string> OnDisconnected;

        public bool IsConnected { get { return _running && _tcp != null && _tcp.Connected; } }
        public ulong LocalEntityId { get; private set; }
        public byte CurrentZoneId { get; private set; }
        public int PingMs { get; private set; }

        private TcpClient _tcp;
        private NetworkStream _stream;
        private Thread _readThread;
        private Thread _writeThread;
        private volatile bool _running;
        private readonly ConcurrentQueue<byte[]> _outbound = new ConcurrentQueue<byte[]>();
        private readonly ConcurrentQueue<DecodedServerPacket> _inbound = new ConcurrentQueue<DecodedServerPacket>();
        private readonly ConcurrentQueue<string> _disconnectReasons = new ConcurrentQueue<string>();
        private readonly AutoResetEvent _writeSignal = new AutoResetEvent(false);
        private readonly Stopwatch _clock = Stopwatch.StartNew();
        private float _pingAccum;

        public bool ConnectAndLogin(string host, int port, string account, string displayName, byte appearanceId, out string error)
        {
            Disconnect();
            error = null;
            try
            {
                _tcp = new TcpClient();
                _tcp.NoDelay = true;
                _tcp.Connect(host, port);
                _stream = _tcp.GetStream();
                _running = true;

                _readThread = new Thread(ReadLoop) { IsBackground = true, Name = "ShanheNetRead" };
                _writeThread = new Thread(WriteLoop) { IsBackground = true, Name = "ShanheNetWrite" };
                _readThread.Start();
                _writeThread.Start();

                Enqueue(NetCodec.EncodeLoginReq(account, displayName, appearanceId));
                return true;
            }
            catch (Exception ex)
            {
                error = ex.Message;
                Disconnect();
                return false;
            }
        }

        public void Disconnect()
        {
            _running = false;
            _writeSignal.Set();
            try { if (_stream != null) _stream.Close(); } catch { }
            try { if (_tcp != null) _tcp.Close(); } catch { }
            _stream = null;
            _tcp = null;
            LocalEntityId = 0;
        }

        public void SendMove(uint seq, Vector3 pos, float yawDeg, byte stateFlags)
        {
            if (IsConnected) Enqueue(NetCodec.EncodeMoveInput(seq, pos.x, pos.y, pos.z, yawDeg, stateFlags));
        }

        public void SendAttack(byte comboStep, Vector3 forward)
        {
            if (IsConnected) Enqueue(NetCodec.EncodeAttackReq(comboStep, forward.x, forward.z));
        }

        public void SendSkill(byte skillId, Vector3 forward)
        {
            if (IsConnected) Enqueue(NetCodec.EncodeSkillReq(skillId, forward.x, forward.z));
        }

        public void SendChat(byte channel, string text)
        {
            if (IsConnected && !string.IsNullOrWhiteSpace(text))
                Enqueue(NetCodec.EncodeChatSend(channel, text));
        }

        public void SendZoneTransfer(byte zoneId)
        {
            if (IsConnected) Enqueue(NetCodec.EncodeZoneTransfer(zoneId));
        }

        public void SendPartyAction(byte action, uint partyId = 0)
        {
            if (IsConnected) Enqueue(NetCodec.EncodePartyReq(action, partyId));
        }

        private void Enqueue(byte[] frame)
        {
            _outbound.Enqueue(frame);
            _writeSignal.Set();
        }

        private void WriteLoop()
        {
            try
            {
                while (_running)
                {
                    byte[] frame;
                    while (_outbound.TryDequeue(out frame))
                    {
                        if (_stream == null) return;
                        _stream.Write(frame, 0, frame.Length);
                    }
                    _writeSignal.WaitOne(25);
                }
            }
            catch (Exception ex)
            {
                if (_running) _disconnectReasons.Enqueue("写入中断: " + ex.Message);
                _running = false;
            }
        }

        private void ReadLoop()
        {
            try
            {
                while (_running && _stream != null)
                {
                    byte[] body = NetCodec.ReadFrameExact(_stream);
                    if (body == null)
                    {
                        if (_running) _disconnectReasons.Enqueue("服务器已断开连接");
                        break;
                    }
                    DecodedServerPacket pkt = NetCodec.DecodeServerBody(body);
                    _inbound.Enqueue(pkt);
                }
            }
            catch (Exception ex)
            {
                if (_running) _disconnectReasons.Enqueue("网络中断: " + ex.Message);
            }
            finally
            {
                _running = false;
            }
        }

        private void Update()
        {
            if (IsConnected)
            {
                _pingAccum += Time.unscaledDeltaTime;
                if (_pingAccum >= 1.5f)
                {
                    _pingAccum = 0f;
                    Enqueue(NetCodec.EncodePing((ulong)_clock.ElapsedMilliseconds));
                }
            }

            DecodedServerPacket pkt;
            while (_inbound.TryDequeue(out pkt))
            {
                switch (pkt.Opcode)
                {
                    case Opcodes.LoginAck:
                        if (pkt.LoginAck.Ok)
                        {
                            LocalEntityId = pkt.LoginAck.EntityId;
                            CurrentZoneId = pkt.LoginAck.ZoneId;
                        }
                        if (OnLoginAck != null) OnLoginAck(pkt.LoginAck);
                        break;
                    case Opcodes.WorldSnapshot:
                        CurrentZoneId = pkt.Snapshot.ZoneId;
                        if (OnWorldSnapshot != null) OnWorldSnapshot(pkt.Snapshot);
                        break;
                    case Opcodes.CombatEvent:
                        if (OnCombatEvent != null) OnCombatEvent(pkt.CombatEvent);
                        break;
                    case Opcodes.BossTelegraph:
                        if (OnBossTelegraph != null) OnBossTelegraph(pkt.BossTelegraph);
                        break;
                    case Opcodes.ChatBroadcast:
                        if (OnChatBroadcast != null) OnChatBroadcast(pkt.Chat);
                        break;
                    case Opcodes.SystemNotice:
                        if (OnSystemNotice != null) OnSystemNotice(pkt.Notice);
                        break;
                    case Opcodes.PlayerStats:
                        CurrentZoneId = pkt.Stats.ZoneId;
                        if (OnPlayerStats != null) OnPlayerStats(pkt.Stats);
                        break;
                    case Opcodes.Pong:
                        long now = _clock.ElapsedMilliseconds;
                        PingMs = (int)Math.Max(0, now - (long)pkt.Pong.ClientTimeMs);
                        break;
                }
            }

            string reason;
            while (_disconnectReasons.TryDequeue(out reason))
            {
                Disconnect();
                if (OnDisconnected != null) OnDisconnected(reason);
            }
        }

        private void OnApplicationQuit()
        {
            Disconnect();
        }

        private void OnDestroy()
        {
            Disconnect();
            _writeSignal.Dispose();
        }
    }
}

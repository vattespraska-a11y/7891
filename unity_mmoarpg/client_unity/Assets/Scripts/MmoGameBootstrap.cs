using UnityEngine;
using UnityEngine.EventSystems;
using ShanheMMO.CameraControl;
using ShanheMMO.Entities;
using ShanheMMO.Net;
using ShanheMMO.Player;
using ShanheMMO.UI;
using ShanheMMO.World;

namespace ShanheMMO
{
    /// <summary>
    /// Single top-level bootstrapper for MainMMO.unity.
    /// Wires NetClient, WorldBootstrap, LocalPlayer, OrbitCamera, RemoteEntities, and HUD together.
    /// </summary>
    public sealed class MmoGameBootstrap : MonoBehaviour
    {
        private MmoNetClient _net;
        private WuxiaWorldBootstrap _world;
        private RemoteEntityManager _entities;
        private MmoHudController _hud;
        private LocalPlayerController _player;
        private WuxiaOrbitCamera _cam;

        private static readonly string[] AppearanceResources = new[]
        {
            "Characters/shenyan",
            "Characters/linzhaowan",
            "Characters/liheng"
        };

        private void Start()
        {
            if (FindFirstObjectByType<EventSystem>() == null)
            {
                GameObject es = new GameObject("EventSystem");
                es.AddComponent<EventSystem>();
                es.AddComponent<StandaloneInputModule>();
            }

            _net = gameObject.AddComponent<MmoNetClient>();
            _world = gameObject.AddComponent<WuxiaWorldBootstrap>();
            _entities = gameObject.AddComponent<RemoteEntityManager>();
            _hud = gameObject.AddComponent<MmoHudController>();

            Camera mainCam = Camera.main;
            if (mainCam == null)
            {
                GameObject camObj = new GameObject("Main Camera");
                camObj.tag = "MainCamera";
                mainCam = camObj.AddComponent<Camera>();
                camObj.AddComponent<AudioListener>();
            }
            _cam = mainCam.GetComponent<WuxiaOrbitCamera>();
            if (_cam == null) _cam = mainCam.gameObject.AddComponent<WuxiaOrbitCamera>();
            _cam.OrbitEnabled = false;
            _cam.OnPresetChanged += label => _hud.ShowToast("视角切换：" + label);

            _world.LoadZone(0);

            _hud.OnLoginRequested += HandleLoginRequested;
            _hud.OnChatSubmitted += (ch, txt) => _net.SendChat(ch, txt);
            _hud.OnZoneRequested += zid => _net.SendZoneTransfer(zid);
            _hud.OnPartyRequested += act => _net.SendPartyAction(act, 0);
            _hud.OnSkillClicked += slot =>
            {
                if (_player != null) _player.TriggerSkill(slot, _player.transform.forward);
            };

            _net.OnLoginAck += HandleLoginAck;
            _net.OnWorldSnapshot += HandleSnapshot;
            _net.OnCombatEvent += HandleCombatEvent;
            _net.OnBossTelegraph += msg => _entities.SpawnBossTelegraph(msg);
            _net.OnChatBroadcast += HandleChatBroadcast;
            _net.OnSystemNotice += msg =>
            {
                _hud.ShowToast(msg.Text);
                _hud.AppendChat("[系统] " + msg.Text);
            };
            _net.OnPlayerStats += stats =>
            {
                _world.LoadZone(stats.ZoneId);
                _hud.UpdateStats(stats, _net.PingMs);
            };
            _net.OnDisconnected += reason =>
            {
                if (_player != null) Destroy(_player.gameObject);
                _entities.ClearAll();
                _cam.OrbitEnabled = false;
                _cam.SetCursorUnlocked(true);
                _hud.ReturnToLogin(reason);
            };

            _entities.OnBossUpdated += boss => _hud.UpdateBossBar(boss);
        }

        private byte _pendingAppearance;

        private void HandleLoginRequested(string host, int port, string account, string displayName, byte appearanceId)
        {
            _pendingAppearance = appearanceId;
            string err;
            if (!_net.ConnectAndLogin(host, port, account, displayName, appearanceId, out err))
                _hud.ShowLoginError("连接失败（请先启动 Rust MMO 服务器）：" + err);
        }

        private void HandleLoginAck(LoginAckMsg ack)
        {
            if (!ack.Ok)
            {
                _hud.ShowLoginError(ack.Message);
                return;
            }
            _world.LoadZone(ack.ZoneId);
            SpawnLocalPlayer(new Vector3(ack.X, ack.Y, ack.Z), _pendingAppearance);
            _hud.EnterWorldHud(ack);
            _cam.Target = _player.transform;
            _cam.OrbitEnabled = true;
            _cam.SetCursorUnlocked(false);
        }

        private void SpawnLocalPlayer(Vector3 spawnPos, byte appearanceId)
        {
            if (_player != null) Destroy(_player.gameObject);
            GameObject pObj = new GameObject("LocalPlayer");
            pObj.tag = "Player";
            pObj.transform.position = spawnPos;

            int idx = Mathf.Clamp(appearanceId, 0, AppearanceResources.Length - 1);
            GameObject prefab = Resources.Load<GameObject>(AppearanceResources[idx]);
            if (prefab != null)
            {
                GameObject vis = Instantiate(prefab, pObj.transform);
                vis.transform.localPosition = Vector3.zero;
                vis.transform.localRotation = Quaternion.identity;
            }
            else
            {
                GameObject cap = GameObject.CreatePrimitive(PrimitiveType.Capsule);
                cap.transform.SetParent(pObj.transform, false);
                cap.transform.localPosition = new Vector3(0f, 0.9f, 0f);
                Destroy(cap.GetComponent<Collider>());
            }

            _player = pObj.AddComponent<LocalPlayerController>();
            _player.Net = _net;
            _player.OrbitCamera = _cam;
            _player.TeleportAuthoritative(spawnPos);
        }

        private void HandleSnapshot(WorldSnapshotMsg snap)
        {
            _world.LoadZone(snap.ZoneId);
            _hud.UpdateOnlineAndPing(snap.OnlineTotal, _net.PingMs);
            _entities.ApplySnapshot(snap, _net.LocalEntityId, serverPos =>
            {
                if (_player != null) _player.ReconcileServerPosition(serverPos);
            });
        }

        private void HandleCombatEvent(CombatEventMsg ev)
        {
            Vector3 pPos = _player != null ? _player.transform.position : Vector3.zero;
            _entities.SpawnCombatPopup(ev, pPos, _net.LocalEntityId);
        }

        private void HandleChatBroadcast(ChatBroadcastMsg msg)
        {
            string ch = msg.Channel == 2 ? "[小队]" : (msg.Channel == 1 ? "[本境]" : "[世界]");
            _hud.AppendChat(string.Format("{0} {1}: {2}", ch, msg.SenderName, msg.Text));
        }

        private void Update()
        {
            bool canControl = !_hud.IsLoginVisible && !_hud.IsTypingChat;
            if (_player != null)
            {
                _player.InputEnabled = canControl;
                _hud.UpdateSkillCooldowns(_player.GetSkillCooldownRemaining);
            }
            if (_cam != null)
            {
                _cam.OrbitEnabled = canControl;
            }
        }
    }
}

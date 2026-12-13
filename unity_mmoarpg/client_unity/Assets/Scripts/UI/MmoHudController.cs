using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.UI;
using ShanheMMO.Entities;
using ShanheMMO.Net;

namespace ShanheMMO.UI
{
    /// <summary>
    /// Self-building uGUI HUD for the Unity 6 MMOARPG vertical slice (zero missing prefab dependencies):
    /// Login/Appearance selector, Status plate, World Boss bar, Zone switcher, Party, Chat, and 5-slot Skill hotbar.
    /// </summary>
    public sealed class MmoHudController : MonoBehaviour
    {
        public event Action<string, int, string, string, byte> OnLoginRequested;
        public event Action<byte, string> OnChatSubmitted;
        public event Action<byte> OnZoneRequested;
        public event Action<byte> OnPartyRequested;
        public event Action<int> OnSkillClicked;

        public bool IsTypingChat { get { return _chatInput != null && _chatInput.isFocused; } }
        public bool IsLoginVisible { get { return _loginPanel != null && _loginPanel.activeSelf; } }

        private Font _uiFont;
        private Canvas _canvas;
        private GameObject _loginPanel;
        private GameObject _hudRoot;

        private InputField _hostInput;
        private InputField _accountInput;
        private InputField _nameInput;
        private Text _appearanceLabel;
        private Text _loginErrorText;
        private byte _selectedAppearance;

        private Text _statusText;
        private Image _hpFill;
        private Image _qiFill;
        private GameObject _bossBarRoot;
        private Text _bossNameText;
        private Image _bossHpFill;
        private Text _chatLogText;
        private InputField _chatInput;
        private Text _toastText;
        private float _toastTimer;
        private readonly Text[] _skillCdLabels = new Text[5];
        private readonly Queue<string> _chatLines = new Queue<string>();

        private ushort _onlineTotal;
        private uint _partyId;
        private byte _zoneId;
        private int _level = 1;
        private uint _gold;
        private uint _cultivation;
        private int _hp = 120, _maxHp = 120, _qi = 45, _maxQi = 45;

        private static readonly string[] AppearanceNames = new[] { "沈砚（青衫剑客）", "林朝晚（绯衣仙侠）", "李恒（玄铁武士）" };
        private static readonly string[] ZoneNames = new[] { "青溪村口", "苍梧山·断魂谷", "东海沧江·听涛古渡" };

        private void Awake()
        {
            _uiFont = Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf");
            if (_uiFont == null) _uiFont = Font.CreateDynamicFontFromOSFont("Microsoft YaHei", 18);
            BuildCanvas();
        }

        private void BuildCanvas()
        {
            GameObject cObj = new GameObject("MMO_HUD_Canvas");
            _canvas = cObj.AddComponent<Canvas>();
            _canvas.renderMode = RenderMode.ScreenSpaceOverlay;
            CanvasScaler scaler = cObj.AddComponent<CanvasScaler>();
            scaler.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            scaler.referenceResolution = new Vector2(1920f, 1080f);
            scaler.matchWidthOrHeight = 0.5f;
            cObj.AddComponent<GraphicRaycaster>();

            BuildLoginOverlay(cObj.transform);
            BuildGameplayHud(cObj.transform);
            _hudRoot.SetActive(false);
        }

        private void BuildLoginOverlay(Transform parent)
        {
            _loginPanel = CreatePanel(parent, "LoginPanel", new Vector2(540f, 440f), new Vector2(0.5f, 0.5f), Vector2.zero, new Color(0.06f, 0.08f, 0.10f, 0.94f));
            CreateLabel(_loginPanel.transform, "山 河 剑 行 · MMOARPG", 32, new Vector2(0f, 165f), new Vector2(480f, 48f), new Color(0.95f, 0.87f, 0.68f), TextAnchor.MiddleCenter);

            _hostInput = CreateInput(_loginPanel.transform, "127.0.0.1:7891", "服务器地址 (IP:Port)", new Vector2(0f, 95f), new Vector2(420f, 42f));
            _accountInput = CreateInput(_loginPanel.transform, "shenyan_" + UnityEngine.Random.Range(100, 999), "账号 ID", new Vector2(0f, 38f), new Vector2(420f, 42f));
            _nameInput = CreateInput(_loginPanel.transform, "沈砚", "角色名", new Vector2(0f, -19f), new Vector2(420f, 42f));

            Button appBtn = CreateButton(_loginPanel.transform, "外装：沈砚（青衫剑客）", new Vector2(0f, -76f), new Vector2(420f, 42f), new Color(0.18f, 0.24f, 0.28f));
            _appearanceLabel = appBtn.GetComponentInChildren<Text>();
            appBtn.onClick.AddListener(() =>
            {
                _selectedAppearance = (byte)((_selectedAppearance + 1) % AppearanceNames.Length);
                _appearanceLabel.text = "外装：" + AppearanceNames[_selectedAppearance];
            });

            Button enterBtn = CreateButton(_loginPanel.transform, "踏 入 江 湖", new Vector2(0f, -142f), new Vector2(260f, 52f), new Color(0.76f, 0.60f, 0.30f));
            enterBtn.GetComponentInChildren<Text>().color = new Color(0.08f, 0.06f, 0.04f);
            enterBtn.onClick.AddListener(SubmitLogin);

            _loginErrorText = CreateLabel(_loginPanel.transform, "", 16, new Vector2(0f, -190f), new Vector2(480f, 30f), new Color(1f, 0.45f, 0.40f), TextAnchor.MiddleCenter);
        }

        private void SubmitLogin()
        {
            string raw = _hostInput.text.Trim();
            string host = "127.0.0.1";
            int port = 7891;
            int colon = raw.LastIndexOf(':');
            if (colon > 0)
            {
                host = raw.Substring(0, colon);
                int parsed;
                if (int.TryParse(raw.Substring(colon + 1), out parsed)) port = parsed;
            }
            else if (!string.IsNullOrEmpty(raw))
            {
                host = raw;
            }
            if (OnLoginRequested != null)
                OnLoginRequested(host, port, _accountInput.text.Trim(), _nameInput.text.Trim(), _selectedAppearance);
        }

        private void BuildGameplayHud(Transform parent)
        {
            _hudRoot = new GameObject("GameplayHud");
            RectTransform rt = _hudRoot.AddComponent<RectTransform>();
            rt.SetParent(parent, false);
            rt.anchorMin = Vector2.zero;
            rt.anchorMax = Vector2.one;
            rt.offsetMin = Vector2.zero;
            rt.offsetMax = Vector2.zero;

            // Top-Left: Player status card
            GameObject st = CreatePanel(_hudRoot.transform, "StatusCard", new Vector2(420f, 130f), new Vector2(0f, 1f), new Vector2(230f, -84f), new Color(0.06f, 0.08f, 0.10f, 0.78f));
            _statusText = CreateLabel(st.transform, "沈砚 Lv.1 | 青溪村口 | 在线 1 | 0ms", 18, new Vector2(0f, 36f), new Vector2(390f, 34f), new Color(0.95f, 0.90f, 0.78f), TextAnchor.MiddleLeft);
            _hpFill = CreateBar(st.transform, new Vector2(0f, -2f), new Vector2(380f, 18f), new Color(0.84f, 0.24f, 0.22f));
            _qiFill = CreateBar(st.transform, new Vector2(0f, -32f), new Vector2(380f, 14f), new Color(0.24f, 0.62f, 0.88f));

            // Top-Center: World Boss Bar
            _bossBarRoot = CreatePanel(_hudRoot.transform, "WorldBossBar", new Vector2(620f, 72f), new Vector2(0.5f, 1f), new Vector2(0f, -56f), new Color(0.10f, 0.04f, 0.05f, 0.85f));
            _bossNameText = CreateLabel(_bossBarRoot.transform, "世界首领", 20, new Vector2(0f, 16f), new Vector2(580f, 28f), new Color(1f, 0.82f, 0.36f), TextAnchor.MiddleCenter);
            _bossHpFill = CreateBar(_bossBarRoot.transform, new Vector2(0f, -14f), new Vector2(560f, 18f), new Color(0.90f, 0.18f, 0.16f));
            _bossBarRoot.SetActive(false);

            // Top-Right: Zone Switcher + Party buttons
            GameObject topR = CreatePanel(_hudRoot.transform, "TopRightBar", new Vector2(460f, 56f), new Vector2(1f, 1f), new Vector2(-250f, -48f), new Color(0.06f, 0.08f, 0.10f, 0.74f));
            for (byte z = 0; z < 3; z++)
            {
                byte zid = z;
                Button zb = CreateButton(topR.transform, z == 0 ? "村口" : (z == 1 ? "苍梧Boss" : "东海Boss"), new Vector2(-165f + z * 110f, 0f), new Vector2(102f, 38f), new Color(0.18f, 0.24f, 0.28f));
                zb.onClick.AddListener(() => { if (OnZoneRequested != null) OnZoneRequested(zid); });
            }
            Button partyBtn = CreateButton(topR.transform, "组队", new Vector2(168f, 0f), new Vector2(96f, 38f), new Color(0.28f, 0.38f, 0.24f));
            partyBtn.onClick.AddListener(() => { if (OnPartyRequested != null) OnPartyRequested(_partyId == 0 ? (byte)0 : (byte)2); });

            // Bottom-Left: MMO Chat Box
            GameObject chat = CreatePanel(_hudRoot.transform, "ChatBox", new Vector2(460f, 210f), new Vector2(0f, 0f), new Vector2(250f, 126f), new Color(0.05f, 0.07f, 0.09f, 0.74f));
            _chatLogText = CreateLabel(chat.transform, "[系统] 鼠标转视角 · WASD 移动 · 1-4 技能 · V 切视角 · Alt 唤出指针", 15, new Vector2(0f, 24f), new Vector2(436f, 144f), new Color(0.88f, 0.90f, 0.92f), TextAnchor.LowerLeft);
            _chatInput = CreateInput(chat.transform, "", "按 Enter 输入世界聊天...", new Vector2(-42f, -76f), new Vector2(346f, 36f));
            Button sendBtn = CreateButton(chat.transform, "发送", new Vector2(178f, -76f), new Vector2(74f, 36f), new Color(0.55f, 0.44f, 0.24f));
            sendBtn.onClick.AddListener(SendChatNow);

            // Bottom-Center: 5-Slot ARPG Skill Bar (Q Dash + 1..4 Martial Skills)
            GameObject bar = CreatePanel(_hudRoot.transform, "SkillBar", new Vector2(480f, 92f), new Vector2(0.5f, 0f), new Vector2(0f, 66f), new Color(0.06f, 0.08f, 0.10f, 0.78f));
            string[] names = new[] { "Q\n踏风", "1\n听雨", "2\n太极", "3\n回春", "4\n剑阵" };
            for (int i = 0; i < 5; i++)
            {
                int slot = i;
                Button sb = CreateButton(bar.transform, names[i], new Vector2(-180f + i * 90f, 0f), new Vector2(78f, 72f), new Color(0.16f, 0.20f, 0.24f));
                sb.onClick.AddListener(() => { if (OnSkillClicked != null) OnSkillClicked(slot); });
                _skillCdLabels[i] = CreateLabel(sb.transform, "", 16, new Vector2(0f, -22f), new Vector2(72f, 22f), new Color(1f, 0.82f, 0.35f), TextAnchor.MiddleCenter);
            }

            // Center Toast
            _toastText = CreateLabel(_hudRoot.transform, "", 24, new Vector2(0f, 360f), new Vector2(900f, 44f), new Color(0.98f, 0.90f, 0.66f), TextAnchor.MiddleCenter);
        }

        private void SendChatNow()
        {
            if (_chatInput == null) return;
            string txt = _chatInput.text.Trim();
            _chatInput.text = "";
            if (!string.IsNullOrEmpty(txt) && OnChatSubmitted != null)
                OnChatSubmitted(0, txt);
        }

        public void ShowLoginError(string msg)
        {
            if (_loginErrorText != null) _loginErrorText.text = msg;
        }

        public void EnterWorldHud(LoginAckMsg ack)
        {
            _loginPanel.SetActive(false);
            _hudRoot.SetActive(true);
            _hp = ack.Hp; _maxHp = Mathf.Max(1, ack.MaxHp);
            _qi = ack.Qi; _maxQi = Mathf.Max(1, ack.MaxQi);
            _level = ack.Level; _cultivation = ack.Cultivation; _gold = ack.Gold; _zoneId = ack.ZoneId;
            ShowToast(ack.Message);
            RefreshStatus(0);
        }

        public void ReturnToLogin(string reason)
        {
            _hudRoot.SetActive(false);
            _loginPanel.SetActive(true);
            ShowLoginError(reason);
        }

        public void UpdateStats(PlayerStatsMsg s, int pingMs)
        {
            _hp = s.Hp; _maxHp = Mathf.Max(1, s.MaxHp);
            _qi = s.Qi; _maxQi = Mathf.Max(1, s.MaxQi);
            _level = s.Level; _cultivation = s.Cultivation; _gold = s.Gold;
            _partyId = s.PartyId; _zoneId = s.ZoneId;
            RefreshStatus(pingMs);
        }

        public void UpdateOnlineAndPing(ushort online, int pingMs)
        {
            _onlineTotal = online;
            RefreshStatus(pingMs);
        }

        public void UpdateSkillCooldowns(Func<int, float> getter)
        {
            for (int i = 0; i < _skillCdLabels.Length; i++)
            {
                if (_skillCdLabels[i] == null) continue;
                float rem = getter(i);
                _skillCdLabels[i].text = rem > 0.05f ? rem.ToString("0.0") + "s" : "";
            }
        }

        public void UpdateBossBar(RemoteEntityManager.TrackedEntity boss)
        {
            if (_bossBarRoot == null) return;
            bool show = boss != null && boss.Hp > 0;
            _bossBarRoot.SetActive(show);
            if (show)
            {
                _bossNameText.text = string.Format("世界首领 · {0}  ({1} / {2})", boss.Name, boss.Hp, boss.MaxHp);
                _bossHpFill.fillAmount = Mathf.Clamp01((float)boss.Hp / Mathf.Max(1, boss.MaxHp));
            }
        }

        public void AppendChat(string line)
        {
            _chatLines.Enqueue(line);
            while (_chatLines.Count > 7) _chatLines.Dequeue();
            if (_chatLogText != null) _chatLogText.text = string.Join("\n", _chatLines.ToArray());
        }

        public void ShowToast(string msg)
        {
            if (_toastText == null) return;
            _toastText.text = msg;
            _toastTimer = 3.2f;
        }

        private void RefreshStatus(int pingMs)
        {
            string zname = _zoneId < ZoneNames.Length ? ZoneNames[_zoneId] : "未知";
            string partyTag = _partyId > 0 ? " 队#" + _partyId : "";
            if (_statusText != null)
                _statusText.text = string.Format("Lv.{0} {1}{2} | 银{3} | 在线{4} | {5}ms", _level, zname, partyTag, _gold, _onlineTotal, pingMs);
            if (_hpFill != null) _hpFill.fillAmount = Mathf.Clamp01((float)_hp / Mathf.Max(1, _maxHp));
            if (_qiFill != null) _qiFill.fillAmount = Mathf.Clamp01((float)_qi / Mathf.Max(1, _maxQi));
        }

        private void Update()
        {
            if (_toastTimer > 0f)
            {
                _toastTimer -= Time.unscaledDeltaTime;
                if (_toastTimer <= 0f && _toastText != null) _toastText.text = "";
            }
            if (!_loginPanel.activeSelf && Input.GetKeyDown(KeyCode.Return))
            {
                if (_chatInput.isFocused) SendChatNow();
                else _chatInput.ActivateInputField();
            }
        }

        private GameObject CreatePanel(Transform parent, string name, Vector2 size, Vector2 anchor, Vector2 anchoredPos, Color bg)
        {
            GameObject obj = new GameObject(name);
            RectTransform rt = obj.AddComponent<RectTransform>();
            rt.SetParent(parent, false);
            rt.anchorMin = anchor;
            rt.anchorMax = anchor;
            rt.sizeDelta = size;
            rt.anchoredPosition = anchoredPos;
            Image img = obj.AddComponent<Image>();
            img.color = bg;
            return obj;
        }

        private Text CreateLabel(Transform parent, string text, int fontSize, Vector2 pos, Vector2 size, Color color, TextAnchor align)
        {
            GameObject obj = new GameObject("Label");
            RectTransform rt = obj.AddComponent<RectTransform>();
            rt.SetParent(parent, false);
            rt.anchoredPosition = pos;
            rt.sizeDelta = size;
            Text t = obj.AddComponent<Text>();
            t.font = _uiFont;
            t.fontSize = fontSize;
            t.color = color;
            t.alignment = align;
            t.text = text;
            t.raycastTarget = false;
            return t;
        }

        private Image CreateBar(Transform parent, Vector2 pos, Vector2 size, Color fill)
        {
            GameObject bg = CreatePanel(parent, "BarBg", size, new Vector2(0.5f, 0.5f), pos, new Color(0.02f, 0.02f, 0.03f, 0.85f));
            GameObject fg = new GameObject("Fill");
            RectTransform rt = fg.AddComponent<RectTransform>();
            rt.SetParent(bg.transform, false);
            rt.anchorMin = Vector2.zero;
            rt.anchorMax = Vector2.one;
            rt.offsetMin = Vector2.zero;
            rt.offsetMax = Vector2.zero;
            Image img = fg.AddComponent<Image>();
            img.color = fill;
            img.type = Image.Type.Filled;
            img.fillMethod = Image.FillMethod.Horizontal;
            img.fillAmount = 1f;
            return img;
        }

        private InputField CreateInput(Transform parent, string initial, string placeholder, Vector2 pos, Vector2 size)
        {
            GameObject obj = CreatePanel(parent, "Input", size, new Vector2(0.5f, 0.5f), pos, new Color(0.11f, 0.14f, 0.17f, 0.95f));
            InputField field = obj.AddComponent<InputField>();
            Text txt = CreateLabel(obj.transform, initial, 18, Vector2.zero, size - new Vector2(18f, 6f), Color.white, TextAnchor.MiddleLeft);
            Text ph = CreateLabel(obj.transform, placeholder, 16, Vector2.zero, size - new Vector2(18f, 6f), new Color(0.55f, 0.60f, 0.64f), TextAnchor.MiddleLeft);
            field.textComponent = txt;
            field.placeholder = ph;
            field.text = initial;
            return field;
        }

        private Button CreateButton(Transform parent, string label, Vector2 pos, Vector2 size, Color bg)
        {
            GameObject obj = CreatePanel(parent, "Btn_" + label, size, new Vector2(0.5f, 0.5f), pos, bg);
            Button btn = obj.AddComponent<Button>();
            CreateLabel(obj.transform, label, 18, Vector2.zero, size, new Color(0.96f, 0.92f, 0.82f), TextAnchor.MiddleCenter);
            return btn;
        }
    }
}

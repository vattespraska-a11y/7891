using System;
using UnityEngine;

namespace ShanheMMO.CameraControl
{
    /// <summary>
    /// Full 360° + pitch (-70° to +18°) third-person Xianxia MMOARPG orbit camera.
    /// - Free mouse-look during exploration; hold Alt or tap Tab/Esc to release cursor for HUD/chat.
    /// - Right/Middle drag fallback when cursor is visible; scroll wheel zooms 2.8m..18m.
    /// - V cycles 3 presets (武侠跟拍 / 近身越肩 / 山河远眺); C resets behind character.
    /// </summary>
    public sealed class WuxiaOrbitCamera : MonoBehaviour
    {
        public event Action<string> OnPresetChanged;

        public Transform Target;
        public bool OrbitEnabled = true;
        public float MouseSensitivity = 2.6f;
        public float DragSensitivity = 3.2f;
        public float ZoomStep = 1.0f;
        public LayerMask CollisionMask = ~0;

        public const float MinPitchDeg = -70f;
        public const float MaxPitchDeg = 18f;
        public const float MinDistance = 2.8f;
        public const float MaxDistance = 18.0f;

        private struct ViewPreset
        {
            public string Label;
            public float Pitch;
            public float Distance;
            public float Fov;
            public float LookHeight;
        }

        private static readonly ViewPreset[] Presets = new[]
        {
            new ViewPreset { Label = "武侠跟拍", Pitch = -20f, Distance = 7.8f, Fov = 48f, LookHeight = 1.30f },
            new ViewPreset { Label = "近身越肩", Pitch = -10f, Distance = 4.2f, Fov = 54f, LookHeight = 1.45f },
            new ViewPreset { Label = "山河远眺", Pitch = -36f, Distance = 13.5f, Fov = 44f, LookHeight = 1.15f }
        };

        private int _presetIndex;
        private float _yawDeg;
        private float _pitchDeg = -20f;
        private float _distance = 7.8f;
        private float _fov = 48f;
        private float _lookHeight = 1.30f;

        private float _targetYawDeg;
        private float _targetPitchDeg = -20f;
        private float _targetDistance = 7.8f;
        private float _targetFov = 48f;
        private float _targetLookHeight = 1.30f;

        private bool _userCursorUnlocked = true;
        private float _shakeAmp;
        private Camera _cam;

        public bool IsMouseCaptured { get { return Cursor.lockState == CursorLockMode.Locked; } }

        private void Awake()
        {
            _cam = GetComponent<Camera>();
            if (_cam == null) _cam = gameObject.AddComponent<Camera>();
            _cam.nearClipPlane = 0.15f;
            _cam.farClipPlane = 260f;
            _cam.fieldOfView = _fov;
        }

        public void SetCursorUnlocked(bool unlocked)
        {
            _userCursorUnlocked = unlocked;
            SyncCursorState();
        }

        public void AddShake(float amount)
        {
            _shakeAmp = Mathf.Max(_shakeAmp, Mathf.Clamp(amount, 0f, 0.5f));
        }

        public Vector3 GetPlanarForward()
        {
            float rad = _yawDeg * Mathf.Deg2Rad;
            Vector3 f = new Vector3(Mathf.Sin(rad), 0f, Mathf.Cos(rad));
            return f.sqrMagnitude > 0.0001f ? f.normalized : Vector3.forward;
        }

        public Vector3 GetPlanarRight()
        {
            Vector3 f = GetPlanarForward();
            return new Vector3(f.z, 0f, -f.x).normalized;
        }

        public void CyclePreset()
        {
            _presetIndex = (_presetIndex + 1) % Presets.Length;
            ViewPreset p = Presets[_presetIndex];
            _targetPitchDeg = p.Pitch;
            _targetDistance = p.Distance;
            _targetFov = p.Fov;
            _targetLookHeight = p.LookHeight;
            if (OnPresetChanged != null) OnPresetChanged(p.Label);
        }

        public void ResetBehindTarget()
        {
            _presetIndex = 0;
            ViewPreset p = Presets[0];
            _targetPitchDeg = p.Pitch;
            _targetDistance = p.Distance;
            _targetFov = p.Fov;
            _targetLookHeight = p.LookHeight;
            if (Target != null) _targetYawDeg = Target.eulerAngles.y;
        }

        private void SyncCursorState()
        {
            bool altHeld = Input.GetKey(KeyCode.LeftAlt) || Input.GetKey(KeyCode.RightAlt);
            bool wantLock = OrbitEnabled && !_userCursorUnlocked && !altHeld;
            Cursor.lockState = wantLock ? CursorLockMode.Locked : CursorLockMode.None;
            Cursor.visible = !wantLock;
        }

        private void Update()
        {
            if (OrbitEnabled)
            {
                if (Input.GetKeyDown(KeyCode.Tab))
                    _userCursorUnlocked = !_userCursorUnlocked;
                else if (Input.GetKeyDown(KeyCode.Escape) && IsMouseCaptured)
                    _userCursorUnlocked = true;
                else if (Input.GetKeyDown(KeyCode.V))
                    CyclePreset();
                else if (Input.GetKeyDown(KeyCode.C))
                    ResetBehindTarget();
            }

            SyncCursorState();

            if (!OrbitEnabled) return;

            float scroll = Input.mouseScrollDelta.y;
            if (Mathf.Abs(scroll) > 0.01f)
                _targetDistance = Mathf.Clamp(_targetDistance - scroll * ZoomStep, MinDistance, MaxDistance);

            bool rightDrag = Input.GetMouseButton(1) || Input.GetMouseButton(2);
            if (IsMouseCaptured || rightDrag)
            {
                float sens = IsMouseCaptured ? MouseSensitivity : DragSensitivity;
                float mx = Input.GetAxisRaw("Mouse X");
                float my = Input.GetAxisRaw("Mouse Y");
                _targetYawDeg += mx * sens;
                _targetPitchDeg = Mathf.Clamp(_targetPitchDeg + my * sens, MinPitchDeg, MaxPitchDeg);
            }
        }

        private void LateUpdate()
        {
            if (Target == null) return;

            float dt = Time.deltaTime;
            float s = Mathf.Clamp01(dt * 15f);
            _yawDeg = Mathf.LerpAngle(_yawDeg, _targetYawDeg, s);
            _pitchDeg = Mathf.Lerp(_pitchDeg, _targetPitchDeg, s);
            _distance = Mathf.Lerp(_distance, _targetDistance, s);
            _fov = Mathf.Lerp(_fov, _targetFov, s);
            _lookHeight = Mathf.Lerp(_lookHeight, _targetLookHeight, s);

            if (_cam != null) _cam.fieldOfView = _fov;

            Vector3 pivot = Target.position + Vector3.up * _lookHeight;
            float elevRad = -_pitchDeg * Mathf.Deg2Rad;
            float yawRad = _yawDeg * Mathf.Deg2Rad;
            float horiz = Mathf.Cos(elevRad) * _distance;
            // Camera sits behind the forward direction (-sin, +sin(elev), -cos)
            Vector3 offset = new Vector3(-Mathf.Sin(yawRad) * horiz, Mathf.Sin(elevRad) * _distance, -Mathf.Cos(yawRad) * horiz);
            Vector3 desired = pivot + offset;
            desired.y = Mathf.Max(desired.y, Target.position.y + 0.35f);

            Vector3 dir = desired - pivot;
            float dist = dir.magnitude;
            RaycastHit hit;
            if (dist > 0.2f && Physics.SphereCast(pivot, 0.22f, dir / dist, out hit, dist, CollisionMask, QueryTriggerInteraction.Ignore))
            {
                if (hit.transform != Target && !hit.transform.IsChildOf(Target))
                {
                    float safeDist = Mathf.Max(1.4f, hit.distance - 0.25f);
                    desired = pivot + (dir / dist) * safeDist;
                }
            }

            if (_shakeAmp > 0.002f)
            {
                desired += new Vector3(
                    Mathf.Sin(Time.time * 42f) * _shakeAmp,
                    Mathf.Cos(Time.time * 55f) * _shakeAmp * 0.6f,
                    0f);
                _shakeAmp = Mathf.Max(0f, _shakeAmp - dt * 1.8f);
            }

            transform.position = Vector3.Lerp(transform.position, desired, 1f - Mathf.Exp(-dt / 0.08f));
            transform.LookAt(pivot, Vector3.up);
        }

        private void OnApplicationFocus(bool hasFocus)
        {
            if (!hasFocus)
            {
                _userCursorUnlocked = true;
                Cursor.lockState = CursorLockMode.None;
                Cursor.visible = true;
            }
        }
    }
}

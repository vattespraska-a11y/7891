using UnityEngine;

namespace ShanheMMO.World
{
    /// <summary>
    /// Builds and switches the three Xianxia zones (青溪村口 / 苍梧山·断魂谷 / 东海沧江·听涛古渡)
    /// with zone-specific atmospheric lighting, fog, ground collider, and landmark markers.
    /// </summary>
    public sealed class WuxiaWorldBootstrap : MonoBehaviour
    {
        private GameObject _zoneRoot;
        private Light _sunLight;
        private byte _activeZone = 255;

        public void LoadZone(byte zoneId)
        {
            if (_activeZone == zoneId && _zoneRoot != null) return;
            _activeZone = zoneId;

            if (_zoneRoot != null) Destroy(_zoneRoot);
            _zoneRoot = new GameObject("Zone_" + zoneId);

            EnsureSunLight();

            // Base ground plane with collider so player & mobs stand cleanly at y=0
            GameObject ground = GameObject.CreatePrimitive(PrimitiveType.Plane);
            ground.name = "GroundTerrain";
            ground.transform.SetParent(_zoneRoot.transform, false);
            ground.transform.localScale = new Vector3(32f, 1f, 32f); // 320m x 320m
            ground.layer = LayerMask.NameToLayer("Ground") >= 0 ? LayerMask.NameToLayer("Ground") : 0;

            Color groundTint;
            Color fogColor;
            Color sunColor;
            float sunIntensity;

            switch (zoneId)
            {
                case 1: // 苍梧山·断魂谷
                    groundTint = new Color(0.24f, 0.28f, 0.24f);
                    fogColor = new Color(0.54f, 0.64f, 0.68f);
                    sunColor = new Color(0.95f, 0.88f, 0.78f);
                    sunIntensity = 1.15f;
                    BuildBossArenaRing(_zoneRoot.transform, Vector3.zero, 14f);
                    break;
                case 2: // 东海沧江·听涛古渡
                    groundTint = new Color(0.32f, 0.36f, 0.34f);
                    fogColor = new Color(0.62f, 0.76f, 0.84f);
                    sunColor = new Color(1.0f, 0.94f, 0.82f);
                    sunIntensity = 1.30f;
                    BuildBossArenaRing(_zoneRoot.transform, new Vector3(-10f, 0f, 6f), 12f);
                    break;
                default: // 0: 青溪村口
                    groundTint = new Color(0.36f, 0.38f, 0.35f);
                    fogColor = new Color(0.76f, 0.82f, 0.86f);
                    sunColor = new Color(1.0f, 0.90f, 0.74f);
                    sunIntensity = 1.25f;
                    BuildVillagePlaza(_zoneRoot.transform);
                    break;
            }

            Renderer gr = ground.GetComponent<Renderer>();
            if (gr != null)
            {
                Material gm = new Material(Shader.Find("Universal Render Pipeline/Lit") ?? Shader.Find("Standard"));
                gm.color = groundTint;
                gr.material = gm;
            }

            RenderSettings.fog = true;
            RenderSettings.fogMode = FogMode.Linear;
            RenderSettings.fogColor = fogColor;
            RenderSettings.fogStartDistance = 28f;
            RenderSettings.fogEndDistance = 135f;
            RenderSettings.ambientLight = fogColor * 0.45f;

            if (_sunLight != null)
            {
                _sunLight.color = sunColor;
                _sunLight.intensity = sunIntensity;
            }
        }

        private void EnsureSunLight()
        {
            if (_sunLight != null) return;
            _sunLight = FindFirstObjectByType<Light>();
            if (_sunLight == null)
            {
                GameObject lo = new GameObject("SunLight");
                _sunLight = lo.AddComponent<Light>();
                _sunLight.type = LightType.Directional;
                _sunLight.shadows = LightShadows.Soft;
                lo.transform.rotation = Quaternion.Euler(42f, -35f, 0f);
            }
        }

        private static void BuildVillagePlaza(Transform parent)
        {
            // Place imported building prefabs if ShanheUnityAutoSetup generated them, else subtle stone pillars
            string[] landmarks = new[] { "Environment/wuxia_mountain_gate", "Environment/wuxia_hall", "Environment/wuxia_cottage" };
            Vector3[] positions = new[] { new Vector3(0f, 0f, -22f), new Vector3(-16f, 0f, -6f), new Vector3(16f, 0f, -6f) };
            for (int i = 0; i < landmarks.Length; i++)
            {
                GameObject prefab = Resources.Load<GameObject>(landmarks[i]);
                if (prefab != null)
                {
                    GameObject inst = Instantiate(prefab, parent);
                    inst.transform.position = positions[i];
                }
                else
                {
                    GameObject marker = GameObject.CreatePrimitive(PrimitiveType.Cube);
                    marker.name = "Landmark_" + i;
                    marker.transform.SetParent(parent, false);
                    marker.transform.position = positions[i] + Vector3.up * 2.5f;
                    marker.transform.localScale = new Vector3(6f, 5f, 4f);
                }
            }
        }

        private static void BuildBossArenaRing(Transform parent, Vector3 center, float radius)
        {
            for (int i = 0; i < 8; i++)
            {
                float ang = i * (Mathf.PI * 2f / 8f);
                GameObject pillar = GameObject.CreatePrimitive(PrimitiveType.Cylinder);
                pillar.name = "ArenaPillar_" + i;
                pillar.transform.SetParent(parent, false);
                pillar.transform.position = center + new Vector3(Mathf.Cos(ang) * radius, 2.2f, Mathf.Sin(ang) * radius);
                pillar.transform.localScale = new Vector3(0.8f, 2.2f, 0.8f);
            }
        }
    }
}

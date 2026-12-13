#if UNITY_EDITOR
using System.IO;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace ShanheMMO.EditorTools
{
    /// <summary>
    /// 1-click Unity 6 Editor setup wizard:
    /// Configures FBX rigged Xianxia character prefabs into Resources/Characters/,
    /// applies the redesigned Xianxia app icon, and generates the playable Assets/Scenes/MainMMO.unity scene.
    /// </summary>
    public static class ShanheUnityAutoSetup
    {
        [MenuItem("山河剑行/一键初始化 MMO 场景与角色预制体")]
        public static void RunOneClickSetup()
        {
            RunSetupCore();
            EditorUtility.DisplayDialog(
                "山河剑行 MMO 初始化完成",
                "已完成：\n1. 古风仙侠角色 FBX 预制体生成 (Assets/Resources/Characters/)\n2. 应用图标配置\n3. 主场景 Assets/Scenes/MainMMO.unity 已打开并加入 Build Settings\n\n请先运行 unity_mmoarpg/启动_MMO服务器.bat，再按 Play 开始联机！",
                "开始体验");
        }

        /// <summary>
        /// Non-interactive CLI entry point for Unity -batchmode -executeMethod automation.
        /// </summary>
        public static void BatchmodeSetup()
        {
            RunSetupCore();
            Debug.Log("SHANHE_UNITY_BATCHMODE_SETUP_OK");
        }

        private static void RunSetupCore()
        {
            EnsureDir("Assets/Resources/Characters");
            EnsureDir("Assets/Resources/Environment");
            EnsureDir("Assets/Scenes");

            ConfigureAppIcon();
            BuildCharacterPrefabs();
            BuildMainScene();

            AssetDatabase.SaveAssets();
            AssetDatabase.Refresh();
        }

        private static void EnsureDir(string path)
        {
            if (!Directory.Exists(path)) Directory.CreateDirectory(path);
        }

        private static void ConfigureAppIcon()
        {
            Texture2D icon = AssetDatabase.LoadAssetAtPath<Texture2D>("Assets/Art/Branding/icon_512.png");
            if (icon != null)
            {
                PlayerSettings.SetIcons(UnityEditor.Build.NamedBuildTarget.Standalone, new[] { icon }, IconKind.Application);
                PlayerSettings.SetIcons(UnityEditor.Build.NamedBuildTarget.Android, new[] { icon }, IconKind.Application);
            }
        }

        private static void BuildCharacterPrefabs()
        {
            string[] fbxFiles = Directory.GetFiles("Assets/Art/Characters", "*.fbx");
            foreach (string fbxPath in fbxFiles)
            {
                string assetPath = fbxPath.Replace('\\', '/');
                ModelImporter importer = AssetImporter.GetAtPath(assetPath) as ModelImporter;
                if (importer != null)
                {
                    importer.animationType = ModelImporterAnimationType.Generic;
                    importer.materialLocation = ModelImporterMaterialLocation.InPrefab;
                    importer.SaveAndReimport();
                }

                GameObject model = AssetDatabase.LoadAssetAtPath<GameObject>(assetPath);
                if (model == null) continue;
                string name = Path.GetFileNameWithoutExtension(assetPath);
                string prefabPath = "Assets/Resources/Characters/" + name + ".prefab";
                GameObject instance = (GameObject)PrefabUtility.InstantiatePrefab(model);
                PrefabUtility.SaveAsPrefabAsset(instance, prefabPath);
                Object.DestroyImmediate(instance);
            }
        }

        private static void BuildMainScene()
        {
            Scene scene = EditorSceneManager.NewScene(NewSceneSetup.DefaultGameObjects, NewSceneMode.Single);
            GameObject boot = new GameObject("ShanheMMO_Bootstrap");
            boot.AddComponent<MmoGameBootstrap>();

            string scenePath = "Assets/Scenes/MainMMO.unity";
            EditorSceneManager.SaveScene(scene, scenePath);
            EditorBuildSettings.scenes = new[] { new EditorBuildSettingsScene(scenePath, true) };
        }
    }
}
#endif

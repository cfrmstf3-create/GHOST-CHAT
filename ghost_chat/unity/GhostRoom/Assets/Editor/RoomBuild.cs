using System.IO;
using GhostRoom;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.SceneManagement;
using UnityEngine;

public static class GhostRoomBuild {
  [MenuItem("GhostRoom/Bu bilgisayar için derle")]
  public static void BuildHost() {
    Directory.CreateDirectory("Assets/Editor");
    SaveMat("Ghost/VertexLit", "GhostGround");
    SaveMat("Ghost/Water", "GhostWater");
    SaveMat("Ghost/Sky", "GhostSky");
    SaveMat("Ghost/Glass", "GhostGlass");
    AssetDatabase.SaveAssets();

    var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
    var room = new GameObject("Room");
    room.AddComponent<RoomApp>();
    if (!AssetDatabase.IsValidFolder("Assets/Scenes")) {
      AssetDatabase.CreateFolder("Assets", "Scenes");
    }
    EditorSceneManager.SaveScene(scene, "Assets/Scenes/Room.unity");
    EditorBuildSettings.scenes = new[] {
      new EditorBuildSettingsScene("Assets/Scenes/Room.unity", true),
    };

    PlayerSettings.productName = "GhostRoom";
    PlayerSettings.companyName = "Ghostech";
    PlayerSettings.runInBackground = true;
    PlayerSettings.visibleInBackground = true;
    PlayerSettings.fullScreenMode = FullScreenMode.Windowed;
    PlayerSettings.defaultScreenWidth = 64;
    PlayerSettings.defaultScreenHeight = 64;
    PlayerSettings.resizableWindow = false;
    PlayerSettings.allowFullscreenSwitch = false;
    PlayerSettings.colorSpace = ColorSpace.Gamma;
    PlayerSettings.SetScriptingBackend(NamedBuildTarget.Standalone, ScriptingImplementation.Mono2x);
    PlayerSettings.SetApiCompatibilityLevel(NamedBuildTarget.Standalone, ApiCompatibilityLevel.NET_Standard_2_0);
    EditorUserBuildSettings.standaloneBuildSubtarget = StandaloneBuildSubtarget.Player;

    BuildTarget target;
    string folder;
    string file;
    if (Application.platform == RuntimePlatform.WindowsEditor) {
      target = BuildTarget.StandaloneWindows64;
      folder = "windows";
      file = "GhostRoom.exe";
    } else if (Application.platform == RuntimePlatform.LinuxEditor) {
      target = BuildTarget.StandaloneLinux64;
      folder = "linux";
      file = "GhostRoom.x86_64";
    } else {
      throw new System.Exception("Oynatıcı yalnız Windows veya Linux editöründe derlenir.");
    }
    if (EditorUserBuildSettings.activeBuildTarget != target) {
      EditorUserBuildSettings.SwitchActiveBuildTarget(NamedBuildTarget.Standalone, target);
      throw new System.Exception("Hedef platform değişti. Derlemeyi bir kez daha çalıştır.");
    }
    var outDir = Path.GetFullPath(Path.Combine(Directory.GetCurrentDirectory(), "..", "build", folder));
    Directory.CreateDirectory(outDir);
    var outPath = Path.Combine(outDir, file);
    var report = BuildPipeline.BuildPlayer(new BuildPlayerOptions {
      scenes = new[] { "Assets/Scenes/Room.unity" },
      locationPathName = outPath,
      target = target,
      options = BuildOptions.None,
    });
    if (report.summary.result != UnityEditor.Build.Reporting.BuildResult.Succeeded) {
      throw new System.Exception("Unity derlemesi tamamlanmadı: " + report.summary.result);
    }
    Debug.Log("GhostRoom oynatıcı hazır: " + outPath);
  }

  static void SaveMat(string shaderName, string assetName) {
    var shader = Shader.Find(shaderName);
    if (shader == null) throw new System.Exception("Shader bulunamadı: " + shaderName);
    if (!AssetDatabase.IsValidFolder("Assets/Resources")) {
      AssetDatabase.CreateFolder("Assets", "Resources");
    }
    var path = "Assets/Resources/" + assetName + ".mat";
    var mat = new Material(shader);
    var existing = AssetDatabase.LoadAssetAtPath<Material>(path);
    if (existing != null) AssetDatabase.DeleteAsset(path);
    AssetDatabase.CreateAsset(mat, path);
  }
}

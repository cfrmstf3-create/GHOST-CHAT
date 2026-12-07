using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using UnityEngine;

namespace GhostRoom {

[Serializable]
class RoomEnvelope {
  public string op;
  public string map;
  public string name;
  public int f;
  public int b;
  public int l;
  public int r;
  public int q;
  public int e;
  public float dx;
  public float dy;
  public float u;
  public float v;
  public PeerPayload[] list;
}

[Serializable]
class PeerPayload {
  public string uid;
  public string name;
  public float x;
  public float y;
  public int seat;
}

[Serializable]
class PlaceMessage {
  public string op;
  public float x;
  public float z;
  public int seat;
}

public class RoomApp : MonoBehaviour {
  const int FrameW = 1600;
  const int FrameH = 900;

  Camera _cam;
  Light _sun;
  Light _fill;
  Material _skyMat;
  Transform _sky;
  RenderTexture _rt;
  RenderTexture _resolve;
  Texture2D _shot;
  int _port;
  bool _streaming;
  float _px;
  float _pz;
  float _face;
  float _orbit;
  float _cameraDistance = 6.2f;
  float _tx;
  float _tz;
  int _seat = -1;
  bool _moving;
  float _nextPlace;
  float _nextFrame;
  int _keyF, _keyB, _keyL, _keyR, _keyQ, _keyE;
  float _look;
  volatile bool _quit;
  readonly object _net = new object();
  TcpClient _client;
  NetworkStream _stream;
  readonly ConcurrentQueue<string> _inbox = new ConcurrentQueue<string>();
  readonly Dictionary<string, Actor> _peers = new Dictionary<string, Actor>();
  readonly HashSet<string> _seen = new HashSet<string>();
  Actor _me;
  string _playerName = "Sen";
  Material _ground;
  Material _water;
  Material _glass;

  void Awake() {
    Application.runInBackground = true;
    Application.targetFrameRate = 30;
    QualitySettings.vSyncCount = 0;
    QualitySettings.antiAliasing = 4;
    QualitySettings.anisotropicFiltering = AnisotropicFiltering.Enable;
    QualitySettings.lodBias = 1.25f;
    QualitySettings.shadows = ShadowQuality.All;
    QualitySettings.shadowResolution = ShadowResolution.High;
    QualitySettings.shadowDistance = 36f;
    QualitySettings.shadowCascades = 2;
    QualitySettings.pixelLightCount = 8;
    RoomMaps.StandardShader = Shader.Find("Standard");
    _ground = Use("GhostGround", "Ghost/VertexLit");
    _water = Use("GhostWater", "Ghost/Water");
    _water.SetColor("_Shallow", new Color(0.22f, 0.66f, 0.7f, 0.78f));
    _water.SetColor("_Deep", new Color(0.03f, 0.14f, 0.26f, 0.94f));
    _glass = Use("GhostGlass", "Ghost/Glass");
    _glass.SetColor("_Color", new Color(0.75f, 0.88f, 0.92f, 0.38f));
    _skyMat = Use("GhostSky", "Ghost/Sky");
    var sky = GameObject.CreatePrimitive(PrimitiveType.Sphere);
    Destroy(sky.GetComponent<Collider>());
    sky.name = "Sky";
    sky.transform.localScale = Vector3.one * 80f;
    sky.GetComponent<Renderer>().sharedMaterial = _skyMat;
    _sky = sky.transform;
    var sunGo = new GameObject("Sun");
    _sun = sunGo.AddComponent<Light>();
    _sun.type = LightType.Directional;
    _sun.shadows = LightShadows.Soft;
    _sun.shadowStrength = 0.72f;
    var fillGo = new GameObject("Fill");
    _fill = fillGo.AddComponent<Light>();
    _fill.type = LightType.Directional;
    _fill.shadows = LightShadows.None;
    _fill.intensity = 0.35f;
    var camGo = new GameObject("Main Camera");
    camGo.tag = "MainCamera";
    _cam = camGo.AddComponent<Camera>();
    _cam.fieldOfView = 50f;
    _cam.nearClipPlane = 0.12f;
    _cam.farClipPlane = 140f;
    _cam.allowMSAA = true;
    camGo.AddComponent<AudioListener>();
    _port = ReadPort();
    _streaming = _port > 0;
    if (_streaming) {
      _rt = new RenderTexture(FrameW, FrameH, 24, RenderTextureFormat.ARGB32);
      _rt.antiAliasing = 4;
      _rt.Create();
      _resolve = new RenderTexture(FrameW, FrameH, 0, RenderTextureFormat.ARGB32);
      _resolve.Create();
      _cam.targetTexture = _rt;
      _shot = new Texture2D(FrameW, FrameH, TextureFormat.RGB24, false);
      Screen.SetResolution(64, 64, FullScreenMode.Windowed);
    }
    OpenMap("fish");
  }

  void Start() {
    if (!_streaming) return;
    var thread = new Thread(ConnectLoop) { IsBackground = true, Name = "ghost-room" };
    thread.Start();
    StartCoroutine(ParkWindow());
  }

  static bool IsWaylandSession() {
    if (Application.platform != RuntimePlatform.LinuxPlayer) return false;
    var sessionType = Environment.GetEnvironmentVariable("XDG_SESSION_TYPE");
    if (!string.IsNullOrEmpty(sessionType) &&
        string.Equals(sessionType, "wayland", StringComparison.OrdinalIgnoreCase)) {
      return true;
    }
    var waylandDisplay = Environment.GetEnvironmentVariable("WAYLAND_DISPLAY");
    return !string.IsNullOrEmpty(waylandDisplay);
  }

  System.Collections.IEnumerator ParkWindow() {
    yield return new WaitForSeconds(0.4f);
    if (Application.isBatchMode || IsWaylandSession()) {
      yield break;
    }
    try {
      var displays = new List<DisplayInfo>();
      Screen.GetDisplayLayout(displays);
      if (displays.Count > 0) {
        Screen.MoveMainWindowTo(displays[0], new Vector2Int(6000, 6000));
      }
    } catch (Exception) {
      // Window manager / compositor may disallow offscreen repositioning.
    }
  }

  void OnDestroy() {
    _quit = true;
    lock (_net) {
      _stream = null;
      if (_client != null) _client.Close();
      _client = null;
    }
    if (_cam != null) _cam.targetTexture = null;
    if (_rt != null) {
      _rt.Release();
      Destroy(_rt);
      _rt = null;
    }
    if (_resolve != null) {
      _resolve.Release();
      Destroy(_resolve);
      _resolve = null;
    }
    if (_shot != null) {
      Destroy(_shot);
      _shot = null;
    }
  }

  void Update() {
    string json;
    while (_inbox.TryDequeue(out json)) Apply(json);
    if (_keyQ != 0) _orbit -= 1.6f * Time.deltaTime;
    if (_keyE != 0) _orbit += 1.6f * Time.deltaTime;
    _orbit -= _look;
    _look = 0f;
    var forward = _keyF - _keyB;
    var strafe = _keyR - _keyL;
    if (!_streaming) {
      if (Input.GetKey(KeyCode.Q)) _orbit -= 1.6f * Time.deltaTime;
      if (Input.GetKey(KeyCode.E)) _orbit += 1.6f * Time.deltaTime;
      if (Input.GetKey(KeyCode.W) || Input.GetKey(KeyCode.UpArrow)) forward += 1;
      if (Input.GetKey(KeyCode.S) || Input.GetKey(KeyCode.DownArrow)) forward -= 1;
      if (Input.GetKey(KeyCode.D) || Input.GetKey(KeyCode.RightArrow)) strafe += 1;
      if (Input.GetKey(KeyCode.A) || Input.GetKey(KeyCode.LeftArrow)) strafe -= 1;
      if (Input.GetMouseButton(1)) _orbit += Input.GetAxis("Mouse X") * 2.2f * Time.deltaTime;
    }
    _moving = false;
    if (forward != 0 || strafe != 0) {
      _seat = -1;
      var mx = Mathf.Sin(_orbit) * forward - Mathf.Cos(_orbit) * strafe;
      var mz = Mathf.Cos(_orbit) * forward + Mathf.Sin(_orbit) * strafe;
      var len = Mathf.Sqrt(mx * mx + mz * mz);
      if (len > 0.001f) {
        var step = 3.6f * Time.deltaTime;
        _px = Mathf.Clamp(_px + mx / len * step, -7.3f, 7.3f);
        _pz = Mathf.Clamp(_pz + mz / len * step, ZMin(), ZMax());
        _tx = _px;
        _tz = _pz;
        _face = Mathf.Atan2(mx, mz);
        _moving = true;
      }
    } else if (_seat < 0) {
      var dx = _tx - _px;
      var dz = _tz - _pz;
      var dist = Mathf.Sqrt(dx * dx + dz * dz);
      if (dist > 0.04f) {
        var step = Mathf.Min(2.6f * Time.deltaTime, dist);
        _px += dx / dist * step;
        _pz += dz / dist * step;
        _face = Mathf.Atan2(dx, dz);
        _moving = true;
      }
    } else {
      _face = RoomMaps.YawToHub(_px, _pz);
    }
    if (_me != null) {
      RoomMaps.Pose(_me, _px, _pz, _face, _seat, _moving);
      if (_me.label != null && _cam != null) {
        _me.label.LookAt(_cam.transform);
        _me.label.Rotate(0f, 180f, 0f);
      }
    }
    foreach (var peer in _peers.Values) {
      var step = 3.2f * Time.deltaTime;
      var p = peer.root.position;
      var dx = peer.target.x - p.x;
      var dz = peer.target.z - p.z;
      var dist = Mathf.Sqrt(dx * dx + dz * dz);
      var moving = dist > 0.05f && peer.seat < 0;
      if (moving) {
        var hop = Mathf.Min(step, dist);
        p.x += dx / dist * hop;
        p.z += dz / dist * hop;
      } else if (peer.seat < 0) {
        p.x = peer.target.x;
        p.z = peer.target.z;
      }
      var yaw = peer.seat >= 0
          ? RoomMaps.YawToHub(p.x, p.z)
          : (moving ? Mathf.Atan2(dx, dz) : peer.root.eulerAngles.y * Mathf.Deg2Rad);
      RoomMaps.Pose(peer, p.x, p.z, yaw, peer.seat, moving);
      if (peer.label != null) {
        peer.label.LookAt(_cam.transform);
        peer.label.Rotate(0f, 180f, 0f);
      }
    }
    if (RoomMaps.FireLight != null) {
      RoomMaps.FireLight.intensity = 2.5f + Mathf.PerlinNoise(Time.time * 5f, 0.4f) * 1.6f;
    }
    if (_streaming && Time.unscaledTime >= _nextPlace) {
      _nextPlace = Time.unscaledTime + 0.12f;
      SendJson(PlaceJson());
    }
  }

  void LateUpdate() {
    if (_cam == null) return;
    var indoor = RoomMaps.Map == "library" || RoomMaps.Map == "raki";
    var distance = Mathf.Clamp(_cameraDistance + (indoor ? 0.2f : -0.2f), 2.8f, 9f);
    var height = indoor ? 2.8f : 2.95f;
    var feet = RoomMaps.Sample(_px, _pz);
    var eye = new Vector3(
        _px - Mathf.Sin(_orbit) * distance,
        feet + height,
        _pz - Mathf.Cos(_orbit) * distance);
    var focus = new Vector3(_px, feet + 1.25f, _pz);
    _cam.transform.position = eye;
    _cam.transform.LookAt(focus);
    if (_sky != null) _sky.position = eye;
    if (!_streaming || _shot == null || Time.unscaledTime < _nextFrame) return;
    _nextFrame = Time.unscaledTime + 1f / 24f;
    Graphics.Blit(_rt, _resolve);
    var prev = RenderTexture.active;
    RenderTexture.active = _resolve;
    _shot.ReadPixels(new Rect(0, 0, FrameW, FrameH), 0, 0, false);
    _shot.Apply(false);
    RenderTexture.active = prev;
    SendRaw(2, _shot.EncodeToJPG(92));
  }

  void OpenMap(string id) {
    if (id != "camp" && id != "library" && id != "grill" && id != "raki" && id != "fish") {
      id = "fish";
    }
    RoomMaps.Map = id;
    Mood(id);
    RoomMaps.Build(transform, _ground, _water, _glass);
    foreach (var peer in _peers.Values) Destroy(peer.root.gameObject);
    _peers.Clear();
    if (_me != null) Destroy(_me.root.gameObject);
    _me = RoomMaps.Person(transform, _playerName, new Color(0.16f, 0.34f, 0.72f), false);
    RoomMaps.Spawn(out _px, out _pz, out _face);
    _tx = _px;
    _tz = _pz;
    _seat = -1;
    _orbit = _face + 0.45f;
    SendJson(PlaceJson());
  }

  void Mood(string map) {
    Color zenith, horizon, sun;
    float density, pitch, yaw, sunI, fill;
    switch (map) {
      case "camp":
        zenith = new Color(0.18f, 0.14f, 0.32f);
        horizon = new Color(0.93f, 0.58f, 0.36f);
        sun = new Color(1f, 0.72f, 0.48f);
        density = 0.018f; pitch = 22f; yaw = -28f; sunI = 1.05f; fill = 0.28f;
        break;
      case "library":
        zenith = new Color(0.62f, 0.58f, 0.5f);
        horizon = new Color(0.9f, 0.82f, 0.68f);
        sun = new Color(1f, 0.9f, 0.75f);
        density = 0.012f; pitch = 50f; yaw = 20f; sunI = 0.35f; fill = 0.55f;
        break;
      case "grill":
        zenith = new Color(0.62f, 0.32f, 0.22f);
        horizon = new Color(0.96f, 0.62f, 0.32f);
        sun = new Color(1f, 0.7f, 0.42f);
        density = 0.016f; pitch = 18f; yaw = 40f; sunI = 1.15f; fill = 0.3f;
        break;
      case "raki":
        zenith = new Color(0.05f, 0.07f, 0.14f);
        horizon = new Color(0.28f, 0.22f, 0.28f);
        sun = new Color(0.55f, 0.62f, 0.85f);
        density = 0.03f; pitch = 28f; yaw = 160f; sunI = 0.22f; fill = 0.12f;
        break;
      default:
        zenith = new Color(0.28f, 0.55f, 0.82f);
        horizon = new Color(0.78f, 0.9f, 0.82f);
        sun = new Color(1f, 0.96f, 0.86f);
        density = 0.012f; pitch = 42f; yaw = -20f; sunI = 1.2f; fill = 0.38f;
        break;
    }
    _skyMat.SetColor("_Zenith", zenith);
    _skyMat.SetColor("_Horizon", horizon);
    RenderSettings.fog = true;
    RenderSettings.fogMode = FogMode.ExponentialSquared;
    RenderSettings.fogColor = horizon;
    RenderSettings.fogDensity = density;
    RenderSettings.ambientMode = UnityEngine.Rendering.AmbientMode.Trilight;
    RenderSettings.ambientSkyColor = zenith;
    RenderSettings.ambientEquatorColor = horizon * 0.85f;
    RenderSettings.ambientGroundColor = new Color(0.16f, 0.14f, 0.1f);
    _cam.backgroundColor = horizon;
    _sun.color = sun;
    _sun.intensity = sunI;
    _sun.transform.rotation = Quaternion.Euler(pitch, yaw, 0f);
    _fill.color = new Color(0.7f, 0.78f, 0.9f);
    _fill.intensity = fill;
    _fill.transform.rotation = Quaternion.Euler(30f, yaw + 160f, 0f);
  }

  void Apply(string json) {
    if (string.IsNullOrEmpty(json)) return;
    RoomEnvelope msg;
    try {
      msg = JsonUtility.FromJson<RoomEnvelope>(json);
    } catch (Exception) {
      return;
    }
    if (msg == null || string.IsNullOrEmpty(msg.op)) return;
    var op = msg.op;
    if (op == "hello" || op == "map") {
      if (!string.IsNullOrEmpty(msg.name)) _playerName = msg.name;
      OpenMap(msg.map ?? "fish");
      return;
    }
    if (op == "keys") {
      _keyF = msg.f;
      _keyB = msg.b;
      _keyL = msg.l;
      _keyR = msg.r;
      _keyQ = msg.q;
      _keyE = msg.e;
      return;
    }
    if (op == "look") {
      _look += msg.dx;
      return;
    }
    if (op == "zoom") {
      _cameraDistance = Mathf.Clamp(_cameraDistance + msg.dy, 2.8f, 9f);
      return;
    }
    if (op == "click") Walk(msg.u, msg.v);
    if (op == "peers") SyncPeers(msg.list);
    if (op == "bye") Application.Quit();
  }

  void Walk(float u, float v) {
    var ray = _cam.ViewportPointToRay(new Vector3(u, v, 0f));
    RaycastHit hit;
    if (!Physics.Raycast(ray, out hit, 80f)) return;
    var seats = RoomMaps.Seats();
    var nearest = -1;
    var best = 0.9f;
    for (var i = 0; i < seats.Length; i++) {
      var taken = false;
      foreach (var peer in _peers.Values) {
        if (peer.seat == i) taken = true;
      }
      if (taken) continue;
      var d = Vector2.Distance(new Vector2(hit.point.x, hit.point.z), seats[i]);
      if (d < best) {
        best = d;
        nearest = i;
      }
    }
    if (nearest >= 0) {
      _seat = nearest;
      _px = seats[nearest].x;
      _pz = seats[nearest].y;
      _tx = _px;
      _tz = _pz;
      _face = RoomMaps.YawToHub(_px, _pz);
      return;
    }
    _seat = -1;
    _tx = Mathf.Clamp(hit.point.x, -7.3f, 7.3f);
    _tz = Mathf.Clamp(hit.point.z, ZMin(), ZMax());
  }

  void SyncPeers(PeerPayload[] list) {
    _seen.Clear();
    if (list != null) {
      for (var i = 0; i < list.Length; i++) {
        var peer = list[i];
        if (peer == null || string.IsNullOrEmpty(peer.uid)) continue;
        var uid = peer.uid;
        _seen.Add(uid);
        var x = peer.x * 12f - 6f;
        var z = peer.y * 12f - 6f;
        var seat = peer.seat;
        var peerName = peer.name ?? "";
        Actor actor;
        if (!_peers.TryGetValue(uid, out actor)) {
          actor = RoomMaps.Person(transform, peerName, Shirt(uid), true);
          actor.target = new Vector3(x, 0f, z);
          _peers[uid] = actor;
        }
        var label = actor.label.GetComponent<TextMesh>();
        if (label != null && peerName.Length > 0) label.text = peerName;
        actor.seat = seat;
        if (seat >= 0) {
          var seats = RoomMaps.Seats();
          if (seat < seats.Length) {
            actor.target = new Vector3(seats[seat].x, 0f, seats[seat].y);
            actor.root.position = actor.target;
          }
        } else {
          actor.target = new Vector3(x, 0f, z);
        }
      }
    }
    var stale = new List<string>();
    foreach (var key in _peers.Keys) {
      if (!_seen.Contains(key)) stale.Add(key);
    }
    foreach (var key in stale) {
      Destroy(_peers[key].root.gameObject);
      _peers.Remove(key);
    }
  }

  void ConnectLoop() {
    for (var i = 0; i < 300 && !_quit; i++) {
      try {
        var client = new TcpClient();
        client.Connect(IPAddress.Loopback, _port);
        lock (_net) {
          _client = client;
          _stream = client.GetStream();
        }
        ReadLoop(client.GetStream());
        return;
      } catch (Exception) {
        Thread.Sleep(200);
      }
    }
  }

  void ReadLoop(NetworkStream stream) {
    try {
      while (!_quit) {
        var head = ReadExact(stream, 8);
        var type = (head[0] << 24) | (head[1] << 16) | (head[2] << 8) | head[3];
        var len = (head[4] << 24) | (head[5] << 16) | (head[6] << 8) | head[7];
        if (len < 0 || len > 1024 * 1024) break;
        var body = ReadExact(stream, len);
        if (type == 1) _inbox.Enqueue(Encoding.UTF8.GetString(body));
      }
    } catch (Exception) {
    }
    lock (_net) {
      _stream = null;
    }
  }

  static byte[] ReadExact(NetworkStream stream, int n) {
    var buf = new byte[n];
    var o = 0;
    while (o < n) {
      var k = stream.Read(buf, o, n - o);
      if (k <= 0) throw new IOException("kapandi");
      o += k;
    }
    return buf;
  }

  void SendJson(string json) {
    SendRaw(1, Encoding.UTF8.GetBytes(json));
  }

  void SendRaw(int type, byte[] payload) {
    lock (_net) {
      if (_stream == null) return;
      try {
        var head = new byte[8];
        head[0] = (byte)((type >> 24) & 255);
        head[1] = (byte)((type >> 16) & 255);
        head[2] = (byte)((type >> 8) & 255);
        head[3] = (byte)(type & 255);
        var len = payload.Length;
        head[4] = (byte)((len >> 24) & 255);
        head[5] = (byte)((len >> 16) & 255);
        head[6] = (byte)((len >> 8) & 255);
        head[7] = (byte)(len & 255);
        _stream.Write(head, 0, 8);
        _stream.Write(payload, 0, payload.Length);
      } catch (Exception) {
        _stream = null;
      }
    }
  }

  string PlaceJson() {
    return JsonUtility.ToJson(new PlaceMessage {
      op = "place",
      x = _px,
      z = _pz,
      seat = _seat,
    });
  }

  static int ReadPort() {
    var args = Environment.GetCommandLineArgs();
    for (var i = 0; i < args.Length - 1; i++) {
      if (args[i] == "-ghost-port") {
        int port;
        if (int.TryParse(args[i + 1], out port)) return port;
      }
    }
    return 0;
  }

  float ZMin() {
    return RoomMaps.Map == "fish" ? -5.2f : -7.3f;
  }

  float ZMax() {
    return RoomMaps.Map == "fish" ? 9.6f : 7.3f;
  }

  static Material Use(string resource, string shaderName) {
    var loaded = Resources.Load<Material>(resource);
    if (loaded != null) return new Material(loaded);
    var shader = Shader.Find(shaderName);
    if (shader == null) shader = Shader.Find("Standard");
    return new Material(shader);
  }

  static Color Shirt(string id) {
    var hash = 17;
    for (var i = 0; i < id.Length; i++) hash = hash * 31 + id[i];
    return Color.HSVToRGB(Mathf.Abs(hash % 360) / 360f, 0.42f, 0.78f);
  }
}

}

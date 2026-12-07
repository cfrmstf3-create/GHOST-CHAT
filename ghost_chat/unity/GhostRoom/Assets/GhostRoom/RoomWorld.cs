using System.Collections.Generic;
using UnityEngine;

namespace GhostRoom {

public class Bob : MonoBehaviour {
  public float amp = 0.08f;
  public float speed = 1.2f;
  public float phase;
  Vector3 _origin;
  bool _ready;

  void LateUpdate() {
    if (!_ready) {
      _origin = transform.position;
      _ready = true;
    }
    var p = _origin;
    p.y += Mathf.Sin(Time.time * speed + phase) * amp;
    transform.position = p;
  }
}

public class Actor {
  public Transform root;
  public Transform legL;
  public Transform legR;
  public Transform armL;
  public Transform armR;
  public Transform label;
  public Vector3 target;
  public int seat = -1;
  public bool remote;
}

public static class RoomMaps {
  public static string Map = "fish";
  public static Transform Root;
  public static Light FireLight;
  public static Shader StandardShader;

  static Mesh _cone;
  static Mesh _ground;

  public static float Sample(float x, float z) {
    if (Map == "library" || Map == "raki") return 0f;
    var n = Mathf.PerlinNoise(x * 0.09f + 3.2f, z * 0.09f + 1.4f);
    var h = (n - 0.42f) * 0.7f;
    if (Map == "fish") h *= 1f - Mathf.Clamp01((z - 1.2f) / 3.2f);
    if ((Map == "camp" || Map == "grill") && x * x + z * z < 9f) {
      var k = 1f - Mathf.Clamp01((x * x + z * z) / 9f);
      h = Mathf.Lerp(h, 0.02f, k);
    }
    return h;
  }

  public static Vector2 Hub() {
    switch (Map) {
      case "raki": return new Vector2(0f, 0.2f);
      case "fish": return new Vector2(0f, 16f);
      default: return Vector2.zero;
    }
  }

  public static float YawToHub(float x, float z) {
    var hub = Hub();
    return Mathf.Atan2(hub.x - x, hub.y - z);
  }

  public static Vector2[] Seats() {
    switch (Map) {
      case "camp": return Ring(0f, 2.25f, 6);
      case "library": return Ring(0f, 1.55f, 6);
      case "grill": return Ring(0f, 2.35f, 6);
      case "raki": return Ring(0.2f, 1.5f, 6);
      default:
        return new[] {
          new Vector2(-0.42f, 2.4f),
          new Vector2(0.42f, 2.4f),
          new Vector2(-0.42f, 4.2f),
          new Vector2(0.42f, 4.2f),
          new Vector2(-0.42f, 6.0f),
          new Vector2(0.42f, 6.0f),
        };
    }
  }

  public static void Spawn(out float x, out float z, out float face) {
    switch (Map) {
      case "raki":
        x = 0f; z = 2.5f; face = Mathf.PI; return;
      case "library":
        x = 0f; z = 2.6f; face = Mathf.PI; return;
      case "camp":
      case "grill":
        x = 0f; z = 3.6f; face = Mathf.PI; return;
      default:
        x = 0f; z = 5.4f; face = 0f; return;
    }
  }

  public static void Build(Transform parent, Material ground, Material water, Material glass) {
    FireLight = null;
    if (Root != null) Object.Destroy(Root.gameObject);
    var world = new GameObject("World");
    world.transform.SetParent(parent, false);
    Root = world.transform;
    var box = world.AddComponent<BoxCollider>();
    box.center = new Vector3(0f, -0.25f, Map == "fish" ? 2f : 0f);
    box.size = new Vector3(48f, 0.5f, 48f);

    var meshGo = new GameObject("Ground");
    meshGo.transform.SetParent(Root, false);
    meshGo.AddComponent<MeshFilter>().sharedMesh = GroundMesh();
    var renderer = meshGo.AddComponent<MeshRenderer>();
    renderer.sharedMaterial = ground;
    renderer.shadowCastingMode = UnityEngine.Rendering.ShadowCastingMode.Off;

    switch (Map) {
      case "camp":
        Camp();
        break;
      case "library":
        Library();
        break;
      case "grill":
        Grill();
        break;
      case "raki":
        Raki(glass);
        break;
      default:
        Fish(water);
        break;
    }
  }

  public static Actor Person(Transform parent, string name, Color shirt, bool remote) {
    var root = new GameObject(remote ? "peer" : "me");
    root.transform.SetParent(parent, false);
    var actor = new Actor { root = root.transform, remote = remote, seat = -1 };
    var skin = new Color(0.72f, 0.52f, 0.38f);
    var pants = new Color(0.12f, 0.16f, 0.28f);
    var shoe = new Color(0.15f, 0.1f, 0.08f);
    Capsule(root.transform, new Vector3(0f, 1.02f, 0f), new Vector3(0.38f, 0.34f, 0.26f), shirt);
    Sphere(root.transform, new Vector3(0f, 1.58f, 0f), 0.2f, skin);
    Sphere(root.transform, new Vector3(0f, 1.72f, 0.02f), 0.2f, new Color(0.18f, 0.1f, 0.06f));
    actor.legL = Limb(root.transform, new Vector3(-0.1f, 0.72f, 0f));
    actor.legR = Limb(root.transform, new Vector3(0.1f, 0.72f, 0f));
    Capsule(actor.legL, new Vector3(0f, -0.28f, 0f), new Vector3(0.13f, 0.26f, 0.13f), pants);
    Capsule(actor.legR, new Vector3(0f, -0.28f, 0f), new Vector3(0.13f, 0.26f, 0.13f), pants);
    Sphere(actor.legL, new Vector3(0f, -0.52f, 0.04f), 0.07f, shoe);
    Sphere(actor.legR, new Vector3(0f, -0.52f, 0.04f), 0.07f, shoe);
    actor.armL = Limb(root.transform, new Vector3(-0.28f, 1.2f, 0f));
    actor.armR = Limb(root.transform, new Vector3(0.28f, 1.2f, 0f));
    Capsule(actor.armL, new Vector3(0f, -0.22f, 0f), new Vector3(0.09f, 0.2f, 0.09f), shirt);
    Capsule(actor.armR, new Vector3(0f, -0.22f, 0f), new Vector3(0.09f, 0.2f, 0.09f), shirt);
    Sphere(actor.armL, new Vector3(0f, -0.4f, 0f), 0.055f, skin);
    Sphere(actor.armR, new Vector3(0f, -0.4f, 0f), 0.055f, skin);
    var labelGo = new GameObject("label");
    labelGo.transform.SetParent(root.transform, false);
    labelGo.transform.localPosition = new Vector3(0f, 1.95f, 0f);
    var text = labelGo.AddComponent<TextMesh>();
    text.text = name;
    text.characterSize = 0.045f;
    text.fontSize = 64;
    text.anchor = TextAnchor.MiddleCenter;
    text.alignment = TextAlignment.Center;
    text.color = Color.white;
    actor.label = labelGo.transform;
    return actor;
  }

  public static void Pose(Actor actor, float x, float z, float yaw, int seat, bool moving) {
    var feet = Sample(x, z);
    actor.root.position = new Vector3(x, feet - (seat >= 0 ? 0.42f : 0f), z);
    actor.root.rotation = Quaternion.Euler(0f, yaw * Mathf.Rad2Deg, 0f);
    if (seat >= 0) {
      actor.legL.localRotation = Quaternion.Euler(-78f, 0f, 6f);
      actor.legR.localRotation = Quaternion.Euler(-78f, 0f, -6f);
      actor.armL.localRotation = Quaternion.Euler(18f, 0f, 8f);
      actor.armR.localRotation = Quaternion.Euler(18f, 0f, -8f);
      return;
    }
    var swing = moving ? Mathf.Sin(Time.time * 8f + x) * 32f : 0f;
    actor.legL.localRotation = Quaternion.Euler(swing, 0f, 0f);
    actor.legR.localRotation = Quaternion.Euler(-swing, 0f, 0f);
    actor.armL.localRotation = Quaternion.Euler(-swing * 0.65f, 0f, 10f);
    actor.armR.localRotation = Quaternion.Euler(swing * 0.65f, 0f, -10f);
  }

  static Vector2[] Ring(float z, float radius, int count) {
    var seats = new Vector2[count];
    for (var i = 0; i < count; i++) {
      var t = i * Mathf.PI * 2f / count;
      seats[i] = new Vector2(Mathf.Sin(t) * radius, z + Mathf.Cos(t) * radius);
    }
    return seats;
  }

  static Mesh GroundMesh() {
    const int n = 70;
    const float span = 40f;
    var verts = new Vector3[(n + 1) * (n + 1)];
    var cols = new Color[verts.Length];
    for (var z = 0; z <= n; z++) {
      for (var x = 0; x <= n; x++) {
        var fx = (x / (float)n - 0.5f) * span;
        var fz = (z / (float)n - 0.5f) * span;
        var i = z * (n + 1) + x;
        verts[i] = new Vector3(fx, Sample(fx, fz), fz);
        cols[i] = Tint(fx, fz);
      }
    }
    var tris = new int[n * n * 6];
    var t = 0;
    for (var z = 0; z < n; z++) {
      for (var x = 0; x < n; x++) {
        var i = z * (n + 1) + x;
        tris[t++] = i;
        tris[t++] = i + n + 1;
        tris[t++] = i + 1;
        tris[t++] = i + 1;
        tris[t++] = i + n + 1;
        tris[t++] = i + n + 2;
      }
    }
    if (_ground != null) Object.Destroy(_ground);
    _ground = new Mesh { indexFormat = UnityEngine.Rendering.IndexFormat.UInt32 };
    _ground.vertices = verts;
    _ground.colors = cols;
    _ground.triangles = tris;
    _ground.RecalculateNormals();
    _ground.RecalculateBounds();
    return _ground;
  }

  static Color Tint(float x, float z) {
    var n = Mathf.PerlinNoise(x * 0.37f + 2f, z * 0.37f);
    if (Map == "fish") {
      var grass = Color.Lerp(new Color(0.2f, 0.46f, 0.16f), new Color(0.42f, 0.6f, 0.22f), n);
      var sand = Color.Lerp(new Color(0.76f, 0.68f, 0.46f), new Color(0.9f, 0.82f, 0.58f), n);
      return Color.Lerp(grass, sand, Mathf.Clamp01((z - 0.4f) / 4.2f));
    }
    if (Map == "library") {
      return Color.Lerp(new Color(0.4f, 0.26f, 0.14f), new Color(0.55f, 0.38f, 0.22f), n);
    }
    if (Map == "raki") {
      return Color.Lerp(new Color(0.22f, 0.16f, 0.13f), new Color(0.12f, 0.1f, 0.1f), n);
    }
    var field = Color.Lerp(new Color(0.16f, 0.4f, 0.14f), new Color(0.4f, 0.56f, 0.18f), n);
    if (x * x + z * z < 10f) {
      var k = 1f - Mathf.Clamp01((x * x + z * z) / 10f);
      field = Color.Lerp(field, new Color(0.4f, 0.26f, 0.13f), k * 0.9f);
    }
    return field;
  }

  static void Camp() {
    Fire(Vector3.zero);
    var seats = Seats();
    for (var i = 0; i < seats.Length; i++) {
      var s = seats[i];
      Log(new Vector3(s.x, 0f, s.y), YawToHub(s.x, s.y) * Mathf.Rad2Deg + 90f);
    }
    Pine(new Vector3(-6.4f, 0f, -4.4f), 1.15f);
    Pine(new Vector3(6.6f, 0f, -3.2f), 0.9f);
    Pine(new Vector3(-5.2f, 0f, 5.6f), 1.25f);
    Pine(new Vector3(5.8f, 0f, 5.2f), 1f);
    Pine(new Vector3(0.4f, 0f, -7.4f), 1.35f);
    Pine(new Vector3(-2.2f, 0f, -6.6f), 0.75f);
    Pine(new Vector3(3.4f, 0f, -6.2f), 0.85f);
    Oak(new Vector3(-7.4f, 0f, 1.4f), 1.1f);
    Oak(new Vector3(7.6f, 0f, 0.2f), 0.95f);
    Oak(new Vector3(2.4f, 0f, 7.2f), 1.2f);
    Rock(new Vector3(1.35f, 0f, 1.15f), 0.45f);
    Rock(new Vector3(-1.2f, 0f, -1.55f), 0.32f);
    Rock(new Vector3(-4.2f, 0f, 2.4f), 0.55f);
  }

  static void Grill() {
    Fire(Vector3.zero);
    var pit = new Color(0.45f, 0.18f, 0.12f);
    var dark = new Color(0.18f, 0.1f, 0.08f);
    Box(Root, new Vector3(0f, 0.28f, 0f), new Vector3(1.15f, 0.42f, 0.7f), pit);
    Box(Root, new Vector3(0f, 0.52f, 0f), new Vector3(0.9f, 0.06f, 0.5f), dark);
    for (var i = -2; i <= 2; i++) {
      Box(Root, new Vector3(i * 0.16f, 0.6f, 0f), new Vector3(0.04f, 0.04f, 0.7f), new Color(0.25f, 0.25f, 0.28f));
    }
    var seats = Seats();
    for (var i = 0; i < seats.Length; i++) {
      var s = seats[i];
      Log(new Vector3(s.x, 0f, s.y), YawToHub(s.x, s.y) * Mathf.Rad2Deg + 90f);
    }
    Oak(new Vector3(-6.8f, 0f, 5.4f), 1.15f);
    Oak(new Vector3(6.6f, 0f, 4.8f), 1f);
    Pine(new Vector3(7.2f, 0f, -3.6f), 1.05f);
    Pine(new Vector3(-6.8f, 0f, -4.6f), 1.2f);
    Rock(new Vector3(2.3f, 0f, -1.7f), 0.4f);
  }

  static void Library() {
    var plaster = new Color(0.78f, 0.7f, 0.58f);
    var beam = new Color(0.35f, 0.22f, 0.12f);
    Wall(new Vector3(0f, 1.7f, -4.3f), new Vector3(9.2f, 3.4f, 0.22f), plaster);
    Wall(new Vector3(-4.5f, 1.7f, 0f), new Vector3(0.22f, 3.4f, 8.8f), plaster);
    Wall(new Vector3(4.5f, 1.7f, 0f), new Vector3(0.22f, 3.4f, 8.8f), plaster);
    Wall(new Vector3(-2.3f, 1.7f, 4.3f), new Vector3(4.2f, 3.4f, 0.22f), plaster);
    Wall(new Vector3(2.3f, 1.7f, 4.3f), new Vector3(4.2f, 3.4f, 0.22f), plaster);
    Wall(new Vector3(0f, 3.15f, 4.3f), new Vector3(1.6f, 0.5f, 0.22f), plaster);
    Box(Root, new Vector3(0f, 3.35f, 0f), new Vector3(9.2f, 0.16f, 8.8f), new Color(0.86f, 0.8f, 0.68f));
    Box(Root, new Vector3(0f, 3.2f, -2f), new Vector3(8.4f, 0.12f, 0.18f), beam);
    Box(Root, new Vector3(0f, 3.2f, 1.4f), new Vector3(8.4f, 0.12f, 0.18f), beam);
    Box(Root, new Vector3(0f, 0.02f, 0f), new Vector3(2.4f, 0.03f, 3.2f), new Color(0.55f, 0.16f, 0.16f));
    Table(new Vector3(0f, 0f, 0f), new Color(0.42f, 0.26f, 0.14f));
    var seats = Seats();
    var cloth = new Color(0.28f, 0.18f, 0.12f);
    for (var i = 0; i < seats.Length; i++) {
      Chair(new Vector3(seats[i].x, 0f, seats[i].y), YawToHub(seats[i].x, seats[i].y) * Mathf.Rad2Deg, cloth);
    }
    Shelf(new Vector3(-2.2f, 0f, -3.7f), 0f);
    Shelf(new Vector3(0f, 0f, -3.7f), 0f);
    Shelf(new Vector3(2.2f, 0f, -3.7f), 0f);
    Shelf(new Vector3(-4.1f, 0f, -1.2f), 90f);
    Shelf(new Vector3(-4.1f, 0f, 1.6f), 90f);
    Shelf(new Vector3(4.1f, 0f, 0.2f), -90f);
    Lamp(new Vector3(0f, 0.82f, 0f), 8f);
    Point(new Vector3(-2.2f, 2.5f, -1.5f), new Color(1f, 0.86f, 0.65f), 2.4f, 7f);
    Point(new Vector3(2.2f, 2.5f, 1.2f), new Color(1f, 0.86f, 0.65f), 2.2f, 7f);
    Books(new Vector3(-0.2f, 0.84f, -0.05f), 0.4f);
    Books(new Vector3(0.28f, 0.84f, 0.12f), -0.5f);
  }

  static void Raki(Material glass) {
    var plaster = new Color(0.49f, 0.38f, 0.29f);
    var timber = new Color(0.22f, 0.12f, 0.075f);
    var glassTint = new Color(0.48f, 0.64f, 0.76f, 0.72f);
    // Open-front room keeps the camera and avatars inside a readable space.
    Box(Root, new Vector3(0f, -0.10f, 0f), new Vector3(15.4f, 0.18f, 15.4f), new Color(0.30f, 0.19f, 0.13f));
    // Back wall has two actual openings; glass and timber never overlap a full wall slab.
    Wall(new Vector3(-5.05f, 1.8f, -7.55f), new Vector3(5.3f, 3.6f, 0.24f), plaster);
    Wall(new Vector3(5.05f, 1.8f, -7.55f), new Vector3(5.3f, 3.6f, 0.24f), plaster);
    Wall(new Vector3(0f, 0.58f, -7.55f), new Vector3(4.8f, 1.16f, 0.24f), plaster);
    Wall(new Vector3(0f, 3.28f, -7.55f), new Vector3(4.8f, 0.64f, 0.24f), plaster);
    Window(new Vector3(-2.4f, 2.0f, -7.39f), glassTint, timber);
    Window(new Vector3(2.4f, 2.0f, -7.39f), glassTint, timber);
    // Side walls frame a single centered window on each side.
    for (var side = -1; side <= 1; side += 2) {
      var x = side * 7.55f;
      Wall(new Vector3(x, 1.8f, -4.65f), new Vector3(0.24f, 3.6f, 5.8f), plaster);
      Wall(new Vector3(x, 1.8f, 4.65f), new Vector3(0.24f, 3.6f, 5.8f), plaster);
      Wall(new Vector3(x, 0.58f, 0f), new Vector3(0.24f, 1.16f, 3.5f), plaster);
      Wall(new Vector3(x, 3.28f, 0f), new Vector3(0.24f, 0.64f, 3.5f), plaster);
      Window(new Vector3(side * 7.39f, 2.0f, 0f), glassTint, timber, true);
      Box(Root, new Vector3(side * 7.39f, 0.2f, 0f), new Vector3(0.12f, 0.28f, 15f), timber);
    }
    Box(Root, new Vector3(0f, 0.2f, -7.39f), new Vector3(15f, 0.28f, 0.12f), timber);
    // A few exposed beams add warmth without covering the scene with a low ceiling.
    for (var z = -5.1f; z <= 5.1f; z += 5.1f) {
      Box(Root, new Vector3(0f, 3.65f, z), new Vector3(15f, 0.2f, 0.3f), timber);
    }
    Box(Root, new Vector3(0f, 0.015f, 0.2f), new Vector3(3.25f, 0.035f, 3.25f), new Color(0.40f, 0.09f, 0.10f));
    Table(new Vector3(0f, 0f, 0.2f), new Color(0.25f, 0.14f, 0.085f));
    var seats = Seats();
    for (var i = 0; i < seats.Length; i++) {
      Chair(new Vector3(seats[i].x, 0f, seats[i].y), YawToHub(seats[i].x, seats[i].y) * Mathf.Rad2Deg, new Color(0.48f, 0.08f, 0.09f));
    }
    GlassCup(glass, new Vector3(0.12f, 0.84f, 0.34f));
    GlassCup(glass, new Vector3(-0.28f, 0.84f, 0.08f));
    GlassCup(glass, new Vector3(0.28f, 0.84f, 0.04f));
    GlassCup(glass, new Vector3(0.02f, 0.84f, 0.5f));
    var bottle = Capsule(Root, new Vector3(-0.05f, 0.98f, 0.22f), new Vector3(0.08f, 0.16f, 0.08f), Color.white);
    var drink = new Material(glass);
    drink.SetColor("_Color", new Color(0.62f, 0.78f, 0.5f, 0.55f));
    bottle.GetComponent<Renderer>().sharedMaterial = drink;
    Lamp(new Vector3(0f, 1.9f, 0.2f), 7.5f);
    Point(new Vector3(-5.5f, 2.8f, -3.2f), new Color(1f, 0.69f, 0.42f), 1.6f, 6f);
    Point(new Vector3(5.5f, 2.8f, -3.2f), new Color(1f, 0.69f, 0.42f), 1.6f, 6f);
  }

  static void Window(Vector3 p, Color glass, Color trim, bool side = false) {
    var paneSize = side ? new Vector3(0.035f, 1.42f, 2.8f) : new Vector3(2.1f, 1.42f, 0.035f);
    Box(Root, p, paneSize, glass);
    if (side) {
      Box(Root, p + new Vector3(-0.08f, -0.78f, 0f), new Vector3(0.16f, 0.09f, 3.0f), trim);
      Box(Root, p + new Vector3(-0.08f, 0.78f, 0f), new Vector3(0.16f, 0.09f, 3.0f), trim);
      Box(Root, p + new Vector3(-0.08f, 0f, -1.52f), new Vector3(0.16f, 1.65f, 0.09f), trim);
      Box(Root, p + new Vector3(-0.08f, 0f, 1.52f), new Vector3(0.16f, 1.65f, 0.09f), trim);
      Box(Root, p + new Vector3(-0.05f, 0f, 0f), new Vector3(0.12f, 1.42f, 0.055f), trim);
    } else {
      Box(Root, p + new Vector3(0f, -0.78f, -0.08f), new Vector3(2.34f, 0.09f, 0.16f), trim);
      Box(Root, p + new Vector3(0f, 0.78f, -0.08f), new Vector3(2.34f, 0.09f, 0.16f), trim);
      Box(Root, p + new Vector3(-1.17f, 0f, -0.08f), new Vector3(0.09f, 1.65f, 0.16f), trim);
      Box(Root, p + new Vector3(1.17f, 0f, -0.08f), new Vector3(0.09f, 1.65f, 0.16f), trim);
      Box(Root, p + new Vector3(0f, 0f, -0.05f), new Vector3(0.055f, 1.42f, 0.12f), trim);
    }
  }

  static void Fish(Material water) {
    var sea = GameObject.CreatePrimitive(PrimitiveType.Plane);
    Object.Destroy(sea.GetComponent<Collider>());
    sea.transform.SetParent(Root, false);
    sea.transform.position = new Vector3(0f, -0.04f, 14f);
    sea.transform.localScale = new Vector3(4.2f, 1f, 2.4f);
    sea.GetComponent<Renderer>().sharedMaterial = water;
    var wood = new Color(0.52f, 0.36f, 0.2f);
    var dark = new Color(0.32f, 0.2f, 0.1f);
    for (var i = 0; i < 18; i++) {
      var z = 2.05f + i * 0.34f;
      var tint = Color.Lerp(wood, dark, (i % 3) * 0.18f);
      Box(Root, new Vector3(0f, 0.16f, z), new Vector3(1.45f, 0.07f, 0.3f), tint);
    }
    for (var i = 0; i < 5; i++) {
      var z = 2.3f + i * 1.4f;
      Post(new Vector3(-0.78f, 0f, z));
      Post(new Vector3(0.78f, 0f, z));
    }
    Box(Root, new Vector3(-0.78f, 0.72f, 4.6f), new Vector3(0.06f, 0.06f, 5.2f), dark);
    Box(Root, new Vector3(0.78f, 0.72f, 4.6f), new Vector3(0.06f, 0.06f, 5.2f), dark);
    Boat(new Vector3(2.5f, 0f, 9.2f));
    Palm(new Vector3(-5.4f, 0f, 2.2f));
    Palm(new Vector3(6f, 0f, 1.4f));
    Oak(new Vector3(8.2f, 0f, -1.6f), 1.1f);
    Rock(new Vector3(-3.4f, 0f, 3.2f), 0.5f);
    Rock(new Vector3(3.6f, 0f, 2.6f), 0.38f);
    Prim(PrimitiveType.Cylinder, new Vector3(0.72f, 0.85f, 5.5f), new Vector3(0.02f, 0.7f, 0.02f), Quaternion.Euler(-50f, 20f, 0f), new Color(0.35f, 0.22f, 0.1f));
    FishBody(new Vector3(-2.6f, 0.05f, 10.2f), 0.2f);
    FishBody(new Vector3(1.5f, 0.02f, 11.4f), 1.4f);
    Box(Root, new Vector3(-1.15f, 0.28f, 3.1f), new Vector3(0.42f, 0.28f, 0.42f), dark);
  }

  static void Fire(Vector3 p) {
    var y = Sample(p.x, p.z);
    for (var i = 0; i < 8; i++) {
      var a = i * Mathf.PI * 2f / 8f;
      Rock(p + new Vector3(Mathf.Sin(a) * 0.62f, 0f, Mathf.Cos(a) * 0.62f), 0.18f);
    }
    for (var i = 0; i < 4; i++) {
      var a = i * Mathf.PI / 2f + 0.4f;
      Log(p + new Vector3(Mathf.Sin(a) * 0.28f, 0f, Mathf.Cos(a) * 0.28f), a * Mathf.Rad2Deg);
    }
    var flames = new GameObject("flames");
    flames.transform.SetParent(Root, false);
    flames.transform.position = new Vector3(p.x, y + 0.18f, p.z);
    var ps = flames.AddComponent<ParticleSystem>();
    var main = ps.main;
    main.startLifetime = 0.7f;
    main.startSpeed = 1.15f;
    main.startSize = new ParticleSystem.MinMaxCurve(0.12f, 0.32f);
    main.startColor = new ParticleSystem.MinMaxGradient(new Color(1f, 0.72f, 0.25f), new Color(1f, 0.28f, 0.05f));
    main.gravityModifier = 0.15f;
    main.maxParticles = 80;
    var emission = ps.emission;
    emission.rateOverTime = 36f;
    var shape = ps.shape;
    shape.shapeType = ParticleSystemShapeType.Cone;
    shape.angle = 14f;
    shape.radius = 0.08f;
    shape.rotation = new Vector3(-90f, 0f, 0f);
    var renderer = flames.GetComponent<ParticleSystemRenderer>();
    var shader = Shader.Find("Particles/Standard Unlit");
    if (shader == null) shader = Shader.Find("Legacy Shaders/Particles/Additive");
    if (shader != null) {
      var mat = new Material(shader);
      mat.SetColor("_Color", new Color(1f, 0.55f, 0.15f, 0.85f));
      renderer.material = mat;
    }
    FireLight = Point(new Vector3(p.x, y + 0.7f, p.z), new Color(1f, 0.55f, 0.22f), 3.4f, 9f);
  }

  static void Pine(Vector3 p, float scale) {
    var y = Sample(p.x, p.z);
    Trunk(new Vector3(p.x, y, p.z), 1.3f * scale, 0.16f * scale);
    var green = new Color(0.12f, 0.38f, 0.16f);
    var light = new Color(0.22f, 0.5f, 0.2f);
    Cone(new Vector3(p.x, y + 1.15f * scale, p.z), new Vector3(1.15f * scale, 1.35f * scale, 1.15f * scale), green);
    Cone(new Vector3(p.x, y + 2.05f * scale, p.z), new Vector3(0.86f * scale, 1.15f * scale, 0.86f * scale), light);
    Cone(new Vector3(p.x, y + 2.85f * scale, p.z), new Vector3(0.52f * scale, 0.9f * scale, 0.52f * scale), green);
  }

  static void Oak(Vector3 p, float scale) {
    var y = Sample(p.x, p.z);
    Trunk(new Vector3(p.x, y, p.z), 1.5f * scale, 0.2f * scale);
    Sphere(Root, new Vector3(p.x, y + 2.15f * scale, p.z), 1.15f * scale, new Color(0.18f, 0.42f, 0.14f));
    Sphere(Root, new Vector3(p.x + 0.45f * scale, y + 2.4f * scale, p.z + 0.2f * scale), 0.75f * scale, new Color(0.28f, 0.52f, 0.18f));
    Sphere(Root, new Vector3(p.x - 0.4f * scale, y + 2.0f * scale, p.z - 0.25f * scale), 0.7f * scale, new Color(0.14f, 0.34f, 0.12f));
  }

  static void Palm(Vector3 p) {
    var y = Sample(p.x, p.z);
    for (var i = 0; i < 5; i++) {
      var t = i / 4f;
      Trunk(new Vector3(p.x + t * 0.35f, y + i * 0.55f, p.z), 0.7f, 0.12f - i * 0.012f);
    }
    var top = new Vector3(p.x + 0.35f, y + 3.1f, p.z);
    for (var i = 0; i < 6; i++) {
      var a = i * Mathf.PI * 2f / 6f;
      var frond = Cone(top + new Vector3(Mathf.Sin(a) * 0.7f, 0.15f, Mathf.Cos(a) * 0.7f), new Vector3(0.18f, 0.85f, 0.55f), new Color(0.2f, 0.55f, 0.16f));
      frond.transform.rotation = Quaternion.Euler(70f, a * Mathf.Rad2Deg, 0f);
    }
  }

  static void Rock(Vector3 p, float scale) {
    var y = Sample(p.x, p.z);
    Sphere(Root, new Vector3(p.x, y + scale * 0.35f, p.z), scale, new Color(0.45f, 0.42f, 0.38f));
  }

  static void Log(Vector3 p, float yaw) {
    var y = Sample(p.x, p.z);
    Prim(PrimitiveType.Cylinder, new Vector3(p.x, y + 0.2f, p.z), new Vector3(0.22f, 0.48f, 0.22f), Quaternion.Euler(90f, yaw, 0f), new Color(0.42f, 0.26f, 0.13f));
  }

  static void Boat(Vector3 p) {
    var hull = new GameObject("boat");
    hull.transform.SetParent(Root, false);
    hull.transform.position = new Vector3(p.x, -0.02f, p.z);
    hull.transform.rotation = Quaternion.Euler(0f, 24f, 0f);
    var bob = hull.AddComponent<Bob>();
    bob.amp = 0.07f;
    bob.speed = 1.1f;
    bob.phase = p.x;
    var wood = new Color(0.5f, 0.3f, 0.14f);
    Box(hull.transform, new Vector3(0f, 0.12f, 0f), new Vector3(0.95f, 0.28f, 2.1f), wood);
    Box(hull.transform, new Vector3(0f, 0.32f, -0.95f), new Vector3(0.7f, 0.28f, 0.12f), new Color(0.38f, 0.2f, 0.1f));
    Box(hull.transform, new Vector3(0f, 0.32f, 0.95f), new Vector3(0.55f, 0.22f, 0.1f), wood);
    var mast = Prim(PrimitiveType.Cylinder, Vector3.zero, new Vector3(0.04f, 0.7f, 0.04f), Quaternion.identity, new Color(0.3f, 0.18f, 0.08f));
    mast.transform.SetParent(hull.transform, false);
    mast.transform.localPosition = new Vector3(0f, 0.9f, -0.1f);
  }

  static void FishBody(Vector3 p, float phase) {
    var go = Cone(p, new Vector3(0.16f, 0.28f, 0.1f), new Color(0.55f, 0.62f, 0.68f));
    go.transform.rotation = Quaternion.Euler(0f, 70f, 80f);
    var bob = go.AddComponent<Bob>();
    bob.amp = 0.12f;
    bob.speed = 1.6f;
    bob.phase = phase;
  }

  static void Post(Vector3 p) {
    var y = Sample(p.x, p.z);
    Prim(PrimitiveType.Cylinder, new Vector3(p.x, y + 0.45f, p.z), new Vector3(0.08f, 0.45f, 0.08f), Quaternion.identity, new Color(0.34f, 0.2f, 0.1f));
  }

  static void Table(Vector3 p, Color color) {
    Box(Root, p + new Vector3(0f, 0.74f, 0f), new Vector3(1.35f, 0.08f, 0.85f), color);
    var leg = new Color(color.r * 0.6f, color.g * 0.6f, color.b * 0.6f);
    Box(Root, p + new Vector3(-0.55f, 0.36f, -0.32f), new Vector3(0.08f, 0.72f, 0.08f), leg);
    Box(Root, p + new Vector3(0.55f, 0.36f, -0.32f), new Vector3(0.08f, 0.72f, 0.08f), leg);
    Box(Root, p + new Vector3(-0.55f, 0.36f, 0.32f), new Vector3(0.08f, 0.72f, 0.08f), leg);
    Box(Root, p + new Vector3(0.55f, 0.36f, 0.32f), new Vector3(0.08f, 0.72f, 0.08f), leg);
  }

  static void Chair(Vector3 p, float yaw, Color color) {
    var root = new GameObject("chair");
    root.transform.SetParent(Root, false);
    root.transform.position = new Vector3(p.x, Sample(p.x, p.z), p.z);
    root.transform.rotation = Quaternion.Euler(0f, yaw, 0f);
    Box(root.transform, new Vector3(0f, 0.48f, 0f), new Vector3(0.46f, 0.07f, 0.46f), color);
    Box(root.transform, new Vector3(0f, 0.78f, -0.2f), new Vector3(0.46f, 0.46f, 0.06f), color);
    var leg = new Color(color.r * 0.55f, color.g * 0.55f, color.b * 0.55f);
    Box(root.transform, new Vector3(-0.18f, 0.24f, -0.18f), new Vector3(0.05f, 0.48f, 0.05f), leg);
    Box(root.transform, new Vector3(0.18f, 0.24f, -0.18f), new Vector3(0.05f, 0.48f, 0.05f), leg);
    Box(root.transform, new Vector3(-0.18f, 0.24f, 0.18f), new Vector3(0.05f, 0.48f, 0.05f), leg);
    Box(root.transform, new Vector3(0.18f, 0.24f, 0.18f), new Vector3(0.05f, 0.48f, 0.05f), leg);
  }

  static void Shelf(Vector3 p, float yaw) {
    var root = new GameObject("shelf");
    root.transform.SetParent(Root, false);
    root.transform.position = new Vector3(p.x, 0f, p.z);
    root.transform.rotation = Quaternion.Euler(0f, yaw, 0f);
    var wood = new Color(0.4f, 0.24f, 0.12f);
    Box(root.transform, new Vector3(0f, 1.15f, 0f), new Vector3(1.7f, 2.3f, 0.08f), wood);
    for (var row = 0; row < 4; row++) {
      var y = 0.35f + row * 0.55f;
      Box(root.transform, new Vector3(0f, y, 0.16f), new Vector3(1.6f, 0.05f, 0.32f), wood);
      Books(root.transform, new Vector3(0f, y + 0.16f, 0.16f), row);
    }
  }

  static void Books(Transform parent, Vector3 p, float salt) {
    var colors = new[] {
      new Color(0.55f, 0.14f, 0.14f),
      new Color(0.15f, 0.28f, 0.55f),
      new Color(0.16f, 0.4f, 0.22f),
      new Color(0.55f, 0.4f, 0.14f),
      new Color(0.32f, 0.18f, 0.4f),
      new Color(0.7f, 0.68f, 0.58f),
    };
    for (var i = 0; i < 6; i++) {
      var h = 0.22f + ((i + Mathf.RoundToInt(Mathf.Abs(salt) * 3f)) % 3) * 0.035f;
      Box(parent, p + new Vector3(-0.42f + i * 0.16f, h * 0.5f, 0f), new Vector3(0.1f, h, 0.18f), colors[i % colors.Length]);
    }
  }

  static void Books(Vector3 p, float salt) {
    Books(Root, p, salt);
  }

  static void Lamp(Vector3 p, float intensity) {
    Sphere(Root, p, 0.1f, new Color(1f, 0.9f, 0.65f));
    var mat = Root.GetChild(Root.childCount - 1).GetComponent<Renderer>().material;
    mat.EnableKeyword("_EMISSION");
    mat.SetColor("_EmissionColor", new Color(1f, 0.85f, 0.5f) * 1.6f);
    Point(p, new Color(1f, 0.82f, 0.55f), intensity, 6f);
  }

  static void GlassCup(Material glass, Vector3 p) {
    var cup = Prim(PrimitiveType.Cylinder, p, new Vector3(0.07f, 0.08f, 0.07f), Quaternion.identity, Color.white);
    cup.GetComponent<Renderer>().sharedMaterial = glass;
  }

  static void Wall(Vector3 p, Vector3 size, Color color) {
    Box(Root, p, size, color);
  }

  static Light Point(Vector3 p, Color color, float intensity, float range) {
    var go = new GameObject("lamp");
    go.transform.SetParent(Root, false);
    go.transform.position = p;
    var light = go.AddComponent<Light>();
    light.type = LightType.Point;
    light.color = color;
    light.intensity = intensity;
    light.range = range;
    light.shadows = LightShadows.None;
    return light;
  }

  static void Trunk(Vector3 p, float height, float radius) {
    Prim(PrimitiveType.Cylinder, p + new Vector3(0f, height * 0.5f, 0f), new Vector3(radius, height * 0.5f, radius), Quaternion.identity, new Color(0.38f, 0.24f, 0.12f));
  }

  static Transform Limb(Transform parent, Vector3 local) {
    var go = new GameObject("limb");
    go.transform.SetParent(parent, false);
    go.transform.localPosition = local;
    return go.transform;
  }

  static GameObject Box(Transform parent, Vector3 p, Vector3 size, Color color) {
    return Prim(PrimitiveType.Cube, parent, p, size, Quaternion.identity, color);
  }

  static GameObject Sphere(Transform parent, Vector3 p, float radius, Color color) {
    return Prim(PrimitiveType.Sphere, parent, p, Vector3.one * radius * 2f, Quaternion.identity, color);
  }

  static GameObject Capsule(Transform parent, Vector3 p, Vector3 scale, Color color) {
    return Prim(PrimitiveType.Capsule, parent, p, scale, Quaternion.identity, color);
  }

  static GameObject Cone(Vector3 p, Vector3 scale, Color color) {
    var go = new GameObject("cone");
    go.transform.SetParent(Root, false);
    go.transform.position = p;
    go.transform.localScale = scale;
    go.AddComponent<MeshFilter>().sharedMesh = ConeMesh();
    var renderer = go.AddComponent<MeshRenderer>();
    var mat = new Material(StandardShader);
    mat.color = color;
    mat.SetFloat("_Glossiness", 0.08f);
    mat.SetFloat("_Metallic", 0f);
    renderer.sharedMaterial = mat;
    return go;
  }

  static GameObject Prim(PrimitiveType type, Vector3 p, Vector3 scale, Quaternion rot, Color color) {
    return Prim(type, Root, p, scale, rot, color);
  }

  static GameObject Prim(PrimitiveType type, Transform parent, Vector3 p, Vector3 scale, Quaternion rot, Color color) {
    var go = GameObject.CreatePrimitive(type);
    var col = go.GetComponent<Collider>();
    if (col != null) Object.Destroy(col);
    go.transform.SetParent(parent, false);
    go.transform.localPosition = p;
    go.transform.localScale = scale;
    go.transform.localRotation = rot;
    var mat = new Material(StandardShader);
    mat.color = color;
    mat.SetFloat("_Glossiness", 0.14f);
    mat.SetFloat("_Metallic", 0f);
    go.GetComponent<Renderer>().sharedMaterial = mat;
    return go;
  }

  static Mesh ConeMesh() {
    if (_cone != null) return _cone;
    const int seg = 12;
    var verts = new List<Vector3> { new Vector3(0f, 1f, 0f) };
    var tris = new List<int>();
    for (var i = 0; i < seg; i++) {
      var a = i * Mathf.PI * 2f / seg;
      verts.Add(new Vector3(Mathf.Cos(a), 0f, Mathf.Sin(a)));
    }
    for (var i = 0; i < seg; i++) {
      tris.Add(0);
      tris.Add(1 + i);
      tris.Add(1 + (i + 1) % seg);
    }
    var center = verts.Count;
    verts.Add(Vector3.zero);
    for (var i = 0; i < seg; i++) {
      tris.Add(center);
      tris.Add(1 + (i + 1) % seg);
      tris.Add(1 + i);
    }
    _cone = new Mesh();
    _cone.SetVertices(verts);
    _cone.SetTriangles(tris, 0);
    _cone.RecalculateNormals();
    return _cone;
  }
}

}

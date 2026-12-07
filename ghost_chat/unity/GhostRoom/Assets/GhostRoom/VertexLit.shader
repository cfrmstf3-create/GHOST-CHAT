Shader "Ghost/VertexLit" {
  Properties {
    _Color ("Color", Color) = (1, 1, 1, 1)
  }
  SubShader {
    Tags { "RenderType" = "Opaque" }
    LOD 200
    CGPROGRAM
    #pragma surface surf Lambert vertex:vert addshadow fullforwardshadows
    #pragma target 3.0
    fixed4 _Color;
    struct Input {
      float3 vertColor;
    };
    void vert(inout appdata_full v, out Input o) {
      UNITY_INITIALIZE_OUTPUT(Input, o);
      o.vertColor = v.color.rgb;
    }
    void surf(Input IN, inout SurfaceOutput o) {
      o.Albedo = IN.vertColor * _Color.rgb;
    }
    ENDCG
  }
  Fallback "Diffuse"
}

Shader "Ghost/Sky" {
  Properties {
    _Zenith ("Zenith", Color) = (0.25, 0.4, 0.75, 1)
    _Horizon ("Horizon", Color) = (0.95, 0.78, 0.55, 1)
  }
  SubShader {
    Tags { "Queue" = "Background" "RenderType" = "Background" }
    Cull Front
    ZWrite Off
    Fog { Mode Off }
    Pass {
      CGPROGRAM
      #pragma vertex vert
      #pragma fragment frag
      #include "UnityCG.cginc"
      float4 _Zenith;
      float4 _Horizon;
      struct appdata { float4 vertex : POSITION; };
      struct v2f {
        float4 pos : SV_POSITION;
        float3 dir : TEXCOORD0;
      };
      v2f vert(appdata v) {
        v2f o;
        o.pos = UnityObjectToClipPos(v.vertex);
        o.dir = v.vertex.xyz;
        return o;
      }
      fixed4 frag(v2f i) : SV_Target {
        float h = normalize(i.dir).y;
        float t = saturate(h * 1.35 + 0.08);
        return lerp(_Horizon, _Zenith, t);
      }
      ENDCG
    }
  }
}

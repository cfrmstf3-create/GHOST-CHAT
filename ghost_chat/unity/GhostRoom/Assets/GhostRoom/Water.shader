Shader "Ghost/Water" {
  Properties {
    _Shallow ("Shallow", Color) = (0.20, 0.62, 0.68, 0.72)
    _Deep ("Deep", Color) = (0.03, 0.16, 0.28, 0.92)
  }
  SubShader {
    Tags { "Queue" = "Transparent" "RenderType" = "Transparent" }
    Blend SrcAlpha OneMinusSrcAlpha
    ZWrite Off
    Cull Off
    Pass {
      CGPROGRAM
      #pragma vertex vert
      #pragma fragment frag
      #include "UnityCG.cginc"
      float4 _Shallow;
      float4 _Deep;
      struct appdata {
        float4 vertex : POSITION;
        float2 uv : TEXCOORD0;
      };
      struct v2f {
        float4 pos : SV_POSITION;
        float2 uv : TEXCOORD0;
        float wave : TEXCOORD1;
      };
      v2f vert(appdata v) {
        float wave = sin(v.vertex.x * 1.6 + _Time.y * 1.35) * 0.045;
        wave += cos(v.vertex.z * 1.25 + _Time.y * 1.05) * 0.035;
        v.vertex.y += wave;
        v2f o;
        o.pos = UnityObjectToClipPos(v.vertex);
        o.uv = v.uv;
        o.wave = wave;
        return o;
      }
      fixed4 frag(v2f i) : SV_Target {
        float spark = sin(i.uv.x * 46 + _Time.y * 2.1) * sin(i.uv.y * 33 - _Time.y * 1.7);
        spark = pow(saturate(spark), 10);
        fixed4 col = lerp(_Deep, _Shallow, saturate(0.45 + i.wave * 7));
        col.rgb += spark * float3(0.55, 0.7, 0.75);
        return col;
      }
      ENDCG
    }
  }
}

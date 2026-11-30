Shader "Ghost/Glass" {
  Properties {
    _Color ("Color", Color) = (0.7, 0.85, 0.9, 0.35)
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
      float4 _Color;
      struct appdata { float4 vertex : POSITION; };
      struct v2f { float4 pos : SV_POSITION; };
      v2f vert(appdata v) {
        v2f o;
        o.pos = UnityObjectToClipPos(v.vertex);
        return o;
      }
      fixed4 frag(v2f i) : SV_Target { return _Color; }
      ENDCG
    }
  }
}

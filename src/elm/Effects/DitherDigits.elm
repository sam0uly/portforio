module Effects.DitherDigits exposing
    ( Model
    , Msg
    , init
    , isAnimating
    , tick
    , update
    , view
    )

import Data.Theme as Theme exposing (Theme)
import Html exposing (Html)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Math.Vector2 as Vec2 exposing (Vec2, vec2)
import Math.Vector3 as Vec3 exposing (Vec3, vec3)
import WebGL exposing (Mesh, Shader)


type alias Ripple =
    { x : Float
    , y : Float
    , age : Float
    }


type alias Model =
    { time : Float
    , targetMouse : ( Float, Float )
    , smoothMouse : ( Float, Float )
    , hovering : Bool
    , presence : Float
    , ripples : List Ripple
    }


type Msg
    = PointerMove Float Float
    | PointerLeave
    | PointerDown Float Float


rippleDuration : Float
rippleDuration =
    1.8


init : Model
init =
    { time = 0
    , targetMouse = ( 0.5, 0.5 )
    , smoothMouse = ( 0.5, 0.5 )
    , hovering = False
    , presence = 0
    , ripples = []
    }


isAnimating : Model -> Bool
isAnimating model =
    model.hovering || model.presence > 0.002 || not (List.isEmpty model.ripples)


update : Msg -> Model -> Model
update msg model =
    case msg of
        PointerMove nx ny ->
            { model
                | targetMouse = ( nx, ny )
                , hovering = True
            }

        PointerLeave ->
            { model | hovering = False }

        PointerDown nx ny ->
            let
                fresh =
                    { x = nx, y = ny, age = 0.0 }

                nextRipples =
                    fresh :: List.take 3 model.ripples
            in
            { model
                | targetMouse = ( nx, ny )
                , hovering = True
                , ripples = nextRipples
            }


tick : Bool -> Float -> Model -> Model
tick motionEnabled dtMs model =
    let
        dt =
            min 0.05 (dtMs / 1000)

        ( tx, ty ) =
            model.targetMouse

        ( sx, sy ) =
            model.smoothMouse

        follow =
            1 - e ^ (-dt / 0.045)

        nextSmooth =
            ( sx + (tx - sx) * follow
            , sy + (ty - sy) * follow
            )

        targetPresence =
            if model.hovering then
                1

            else
                0

        presenceRate =
            if model.hovering then
                1 - e ^ (-dt / 0.12)

            else
                1 - e ^ (-dt / 0.32)

        nextPresence =
            model.presence + (targetPresence - model.presence) * presenceRate

        nextRipples =
            model.ripples
                |> List.map (\r -> { r | age = r.age + dt })
                |> List.filter (\r -> r.age < rippleDuration)

        nextTime =
            if motionEnabled then
                model.time + dt

            else
                model.time
    in
    { model
        | time = nextTime
        , smoothMouse = nextSmooth
        , presence =
            if nextPresence < 0.002 && not model.hovering then
                0

            else
                nextPresence
        , ripples = nextRipples
    }


pointerDecoder : (Float -> Float -> Msg) -> Decode.Decoder Msg
pointerDecoder toMsg =
    Decode.map4
        (\ox oy cw ch ->
            let
                w =
                    max 1 cw

                h =
                    max 1 ch

                nx =
                    clamp 0 1 (ox / w)

                ny =
                    clamp 0 1 (1 - (oy / h))
            in
            toMsg nx ny
        )
        (Decode.field "offsetX" Decode.float)
        (Decode.field "offsetY" Decode.float)
        (Decode.at [ "currentTarget", "clientWidth" ] Decode.float)
        (Decode.at [ "currentTarget", "clientHeight" ] Decode.float)


touchEndDecoder : Decode.Decoder Msg
touchEndDecoder =
    Decode.field "pointerType" Decode.string
        |> Decode.andThen
            (\kind ->
                if kind == "touch" then
                    Decode.succeed PointerLeave

                else
                    Decode.fail "keep mouse hover"
            )


rippleAt : Int -> List Ripple -> Vec3
rippleAt index list =
    case List.drop index list |> List.head of
        Just r ->
            vec3 r.x r.y r.age

        Nothing ->
            vec3 0.5 0.5 -1.0


digitsToVec3 : String -> Vec3
digitsToVec3 codeStr =
    let
        toDigit c =
            case c of
                '0' ->
                    0.0

                '3' ->
                    3.0

                '4' ->
                    4.0

                '5' ->
                    5.0

                _ ->
                    0.0
    in
    case String.toList codeStr of
        [ a, b, c ] ->
            vec3 (toDigit a) (toDigit b) (toDigit c)

        _ ->
            vec3 4.0 0.0 4.0


view : Theme -> String -> Model -> Html Msg
view theme codeStr model =
    let
        ( mx, my ) =
            model.smoothMouse
    in
    WebGL.toHtmlWith
        [ WebGL.alpha True ]
        [ Attr.width 140
        , Attr.height 56
        , Attr.attribute "role" "img"
        , Attr.attribute "aria-label" ("Interactive Bayer-dithered " ++ codeStr ++ " status code")
        , Attr.class "block w-full max-w-[18rem] sm:max-w-[22rem] aspect-[140/56] pixel-crisp cursor-crosshair select-none touch-none"
        , Events.on "pointermove" (pointerDecoder PointerMove)
        , Events.on "pointerleave" (Decode.succeed PointerLeave)
        , Events.on "pointerup" touchEndDecoder
        , Events.on "pointercancel" (Decode.succeed PointerLeave)
        , Events.on "pointerdown" (pointerDecoder PointerDown)
        ]
        [ WebGL.entity
            vertexShader
            fragmentShader
            quadMesh
            { uTime = model.time
            , uResolution = vec2 140 56
            , uMouse = vec2 mx my
            , uPresence = model.presence
            , uRipple0 = rippleAt 0 model.ripples
            , uRipple1 = rippleAt 1 model.ripples
            , uRipple2 = rippleAt 2 model.ripples
            , uRipple3 = rippleAt 3 model.ripples
            , uIsLight = Theme.isLightFloat theme
            , uDigits = digitsToVec3 codeStr
            }
        ]


type alias Vertex =
    { position : Vec2
    }


quadMesh : Mesh Vertex
quadMesh =
    WebGL.triangles
        [ ( Vertex (vec2 -1 -1)
          , Vertex (vec2 3 -1)
          , Vertex (vec2 -1 3)
          )
        ]


type alias Uniforms =
    { uTime : Float
    , uResolution : Vec2
    , uMouse : Vec2
    , uPresence : Float
    , uRipple0 : Vec3
    , uRipple1 : Vec3
    , uRipple2 : Vec3
    , uRipple3 : Vec3
    , uIsLight : Float
    , uDigits : Vec3
    }


vertexShader : Shader Vertex Uniforms { vUv : Vec2 }
vertexShader =
    [glsl|
        attribute vec2 position;
        varying vec2 vUv;
        void main() {
            vUv = position * 0.5 + 0.5;
            gl_Position = vec4(position, 0.0, 1.0);
        }
    |]


fragmentShader : Shader {} Uniforms { vUv : Vec2 }
fragmentShader =
    [glsl|
        precision highp float;

        varying vec2 vUv;

        uniform float uTime;
        uniform vec2 uResolution;
        uniform vec2 uMouse;
        uniform float uPresence;
        uniform vec3 uRipple0;
        uniform vec3 uRipple1;
        uniform vec3 uRipple2;
        uniform vec3 uRipple3;
        uniform float uIsLight;
        uniform vec3 uDigits;

        float bayer2(vec2 a) {
            a = floor(a);
            return fract(a.x * 0.5 + a.y * a.y * 0.75);
        }

        float bayer4(vec2 a) {
            return bayer2(0.5 * a) * 0.25 + bayer2(a);
        }

        float boxSdf(vec2 p, vec2 bMin, vec2 bMax) {
            vec2 center = 0.5 * (bMin + bMax);
            vec2 halfSize = 0.5 * (bMax - bMin);
            vec2 d = abs(p - center) - halfSize;
            return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
        }

        float digitSdf(float digit, vec2 p) {
            float d = 10.0;
            if (digit < 0.5) {
                d = min(d, boxSdf(p, vec2(1.0, 0.0), vec2(4.0, 1.0)));
                d = min(d, boxSdf(p, vec2(1.0, 6.0), vec2(4.0, 7.0)));
                d = min(d, boxSdf(p, vec2(0.0, 1.0), vec2(1.0, 6.0)));
                d = min(d, boxSdf(p, vec2(4.0, 1.0), vec2(5.0, 6.0)));
            } else if (digit < 3.5) {
                d = min(d, boxSdf(p, vec2(0.0, 0.0), vec2(4.0, 1.0)));
                d = min(d, boxSdf(p, vec2(1.0, 3.0), vec2(4.0, 4.0)));
                d = min(d, boxSdf(p, vec2(0.0, 6.0), vec2(4.0, 7.0)));
                d = min(d, boxSdf(p, vec2(4.0, 1.0), vec2(5.0, 3.0)));
                d = min(d, boxSdf(p, vec2(4.0, 4.0), vec2(5.0, 6.0)));
            } else if (digit < 4.5) {
                d = min(d, boxSdf(p, vec2(0.0, 0.0), vec2(1.0, 4.0)));
                d = min(d, boxSdf(p, vec2(0.0, 3.0), vec2(5.0, 4.0)));
                d = min(d, boxSdf(p, vec2(4.0, 0.0), vec2(5.0, 7.0)));
            } else {
                d = min(d, boxSdf(p, vec2(0.0, 0.0), vec2(5.0, 1.0)));
                d = min(d, boxSdf(p, vec2(0.0, 1.0), vec2(1.0, 4.0)));
                d = min(d, boxSdf(p, vec2(0.0, 3.0), vec2(4.0, 4.0)));
                d = min(d, boxSdf(p, vec2(4.0, 4.0), vec2(5.0, 6.0)));
                d = min(d, boxSdf(p, vec2(0.0, 6.0), vec2(4.0, 7.0)));
            }
            return d;
        }

        float codeSdf(vec2 uv) {
            vec2 g = vec2(uv.x * 19.5 - 1.0, (1.0 - uv.y) * 8.2 - 0.6);
            float d0 = digitSdf(uDigits.x, g - vec2(0.0, 0.0));
            float d1 = digitSdf(uDigits.y, g - vec2(6.25, 0.0));
            float d2 = digitSdf(uDigits.z, g - vec2(12.5, 0.0));
            return min(d0, min(d1, d2));
        }

        vec3 paletteSample(float t) {
            vec3 c1 = vec3(0.169, 0.333, 0.702);
            vec3 c2 = vec3(0.545, 0.459, 1.000);
            vec3 c3 = vec3(1.000, 0.310, 0.749);
            vec3 c4 = vec3(1.000, 0.596, 0.353);
            vec3 c5 = vec3(0.361, 0.875, 0.918);

            float s = fract(t) * 5.0;
            if (s < 1.0) return mix(c1, c2, s);
            if (s < 2.0) return mix(c2, c3, s - 1.0);
            if (s < 3.0) return mix(c3, c4, s - 2.0);
            if (s < 4.0) return mix(c4, c5, s - 3.0);
            return mix(c5, c1, s - 4.0);
        }

        void applyRipple(
            vec3 rip,
            vec2 aspectUv,
            float aspect,
            inout vec2 totalWarp,
            inout float totalBoost,
            inout float totalHue
        ) {
            float age = rip.z;
            if (age < 0.0 || age >= 1.8) {
                return;
            }
            vec2 aspectRip = vec2((rip.x - 0.5) * aspect, rip.y - 0.5);
            vec2 diff = aspectUv - aspectRip;
            float dist = length(diff);
            float life = age / 1.8;
            float fadeOut = (1.0 - life) * (1.0 - life);
            float travel = age * 1.45;
            float ring = exp(-pow((dist - travel) / 0.14, 2.0)) * fadeOut;
            float wave = sin((dist - travel) * 28.0) * ring;
            vec2 dir = diff / max(dist, 0.001);
            totalWarp += dir * wave * 0.032;
            totalBoost += ring * 0.75;
            totalHue += ring * 0.65;
        }

        void main() {
            float aspect = uResolution.x / uResolution.y;
            vec2 cell = floor(gl_FragCoord.xy);
            vec2 uv = (cell + 0.5) / uResolution;
            vec2 aspectUv = vec2((uv.x - 0.5) * aspect, uv.y - 0.5);

            vec2 aspectMouse = vec2((uMouse.x - 0.5) * aspect, uMouse.y - 0.5);
            vec2 mDiff = aspectUv - aspectMouse;
            float mDist = length(mDiff);
            float mFalloff = exp(-mDist * mDist * 6.5) * uPresence;
            vec2 mDir = mDiff / max(mDist, 0.001);

            vec2 warp = mDir * mFalloff * 0.032 * sin(uTime * 6.0 - mDist * 16.0);
            float boost = mFalloff * 0.55;
            float hueMix = mFalloff * 0.9;

            applyRipple(uRipple0, aspectUv, aspect, warp, boost, hueMix);
            applyRipple(uRipple1, aspectUv, aspect, warp, boost, hueMix);
            applyRipple(uRipple2, aspectUv, aspect, warp, boost, hueMix);
            applyRipple(uRipple3, aspectUv, aspect, warp, boost, hueMix);

            vec2 sampleUv = uv + warp + vec2(0.0, sin(uv.x * 12.0 + uTime * 1.6) * 0.004);
            float sdf = codeSdf(sampleUv);

            float inside = smoothstep(0.14, -0.06, sdf);
            float halo = exp(-max(sdf, 0.0) * 4.5) * (0.28 * mFalloff + 0.5 * boost);

            float vertGrad = clamp(1.0 - (1.0 - uv.y) * 0.78, 0.22, 1.0);
            float shimmer = 0.07 * sin(uv.x * 10.0 - uTime * 1.8 + uv.y * 6.0);
            float field = inside * (vertGrad + shimmer + boost * 0.35) + halo;

            float threshold = bayer4(cell);
            if (field <= threshold || field <= 0.04) {
                gl_FragColor = vec4(0.0, 0.0, 0.0, 0.0);
            } else {
                vec3 baseFg = mix(vec3(0.957, 0.957, 0.965), vec3(0.055, 0.055, 0.071), uIsLight);
                float colorT = uv.x * 0.75 + uv.y * 0.35 + uTime * 0.14 + mDist * 0.4;
                vec3 accent = paletteSample(colorT);
                float colorAmt = clamp(0.14 + hueMix * 0.95, 0.0, 1.0);
                vec3 col = mix(baseFg, accent, colorAmt);
                gl_FragColor = vec4(col, 1.0);
            }
        }
    |]

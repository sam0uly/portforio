module Effects.DitherTop exposing (Model, Msg, init, isAnimating, tick, triggerRipple, update, view)

import Data.Theme as Theme exposing (Theme)
import Html exposing (Html)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Math.Vector2 as Vec2 exposing (Vec2, vec2)
import Math.Vector3 as Vec3 exposing (Vec3, vec3)
import Math.Vector4 as Vec4 exposing (Vec4, vec4)
import Task
import WebGL exposing (Mesh, Shader)
import WebGL.Texture as Texture exposing (Texture)


type alias Ripple =
    { x : Float
    , y : Float
    , age : Float
    , strength : Float
    }


type alias Stir =
    { x : Float
    , y : Float
    , vx : Float
    , vy : Float
    , age : Float
    }


type alias Model =
    { texture : Maybe Texture
    , time : Float
    , intro : Float
    , targetMouse : ( Float, Float )
    , smoothMouse : ( Float, Float )
    , hovering : Bool
    , dragging : Bool
    , charge : Float
    , chargePos : ( Float, Float )
    , presence : Float
    , ripples : List Ripple
    , stirs : List Stir
    }


type Msg
    = TextureLoaded (Result Texture.Error Texture)
    | PointerMove Float Float
    | PointerLeave
    | PointerDown Float Float
    | PointerUp


rippleDuration : Float
rippleDuration =
    1.4


stirDuration : Float
stirDuration =
    0.9


init : Bool -> ( Model, Cmd Msg )
init prefersReduced =
    let
        texOptions =
            { magnify = Texture.linear
            , minify = Texture.linear
            , horizontalWrap = Texture.clampToEdge
            , verticalWrap = Texture.clampToEdge
            , flipY = True
            }
    in
    ( { texture = Nothing
      , time = 0
      , intro =
            if prefersReduced then
                1.0

            else
                0.0
      , targetMouse = ( 0.5, 0.5 )
      , smoothMouse = ( 0.5, 0.5 )
      , hovering = False
      , dragging = False
      , charge = 0.0
      , chargePos = ( 0.5, 0.5 )
      , presence = 0
      , ripples = []
      , stirs = []
      }
    , Texture.loadWith texOptions "/images/sam0-avatar.png"
        |> Task.attempt TextureLoaded
    )


isAnimating : Model -> Bool
isAnimating model =
    model.intro
        < 1.0
        || model.hovering
        || model.presence
        > 0.005
        || model.charge
        > 0.004
        || not (List.isEmpty model.ripples)
        || not (List.isEmpty model.stirs)


triggerRipple : Model -> Model
triggerRipple model =
    let
        fresh =
            { x = 0.5, y = 0.52, age = 0.0, strength = 1.0 }
    in
    { model | ripples = fresh :: List.take 3 model.ripples }


update : Msg -> Model -> Model
update msg model =
    case msg of
        TextureLoaded (Ok tex) ->
            { model | texture = Just tex }

        TextureLoaded (Err _) ->
            model

        PointerMove nx ny ->
            let
                ( tx, ty ) =
                    model.targetMouse

                dx =
                    nx - tx

                dy =
                    ny - ty

                dist =
                    sqrt (dx * dx + dy * dy)

                nextStirs =
                    if dist > 0.008 then
                        let
                            dragGain =
                                if model.dragging then
                                    1.35

                                else
                                    1.0

                            freshStir =
                                { x = nx
                                , y = ny
                                , vx = clamp -0.18 0.18 (dx * dragGain)
                                , vy = clamp -0.18 0.18 (dy * dragGain)
                                , age = 0.0
                                }
                        in
                        List.take 4 (freshStir :: model.stirs)

                    else
                        model.stirs
            in
            { model
                | targetMouse = ( nx, ny )
                , hovering = True
                , chargePos =
                    if model.dragging then
                        ( nx, ny )

                    else
                        model.chargePos
                , stirs = nextStirs
            }

        PointerLeave ->
            { model
                | hovering = False
                , dragging = False
            }

        PointerDown nx ny ->
            let
                ( tx, ty ) =
                    model.targetMouse

                dx =
                    nx - tx

                dy =
                    ny - ty

                freshRipple =
                    { x = nx, y = ny, age = 0.0, strength = 1.0 }

                freshStir =
                    { x = nx
                    , y = ny
                    , vx = clamp -0.12 0.12 (dx * 0.5 + 0.025)
                    , vy = clamp -0.12 0.12 (dy * 0.5 + 0.035)
                    , age = 0.0
                    }
            in
            { model
                | targetMouse = ( nx, ny )
                , hovering = True
                , dragging = True
                , chargePos = ( nx, ny )
                , ripples = freshRipple :: List.take 3 model.ripples
                , stirs = List.take 4 (freshStir :: model.stirs)
            }

        PointerUp ->
            let
                nextRipples =
                    if model.charge > 0.14 then
                        let
                            fresh =
                                { x = Tuple.first model.chargePos
                                , y = Tuple.second model.chargePos
                                , age = 0.0
                                , strength = 1.0 + model.charge * 1.15
                                }
                        in
                        fresh :: List.take 3 model.ripples

                    else
                        model.ripples
            in
            { model
                | dragging = False
                , charge = 0.0
                , ripples = nextRipples
            }


tick : Bool -> Float -> Model -> Model
tick motionEnabled dtMs model =
    if not (isAnimating model) then
        model

    else
        let
            dt =
                min 0.05 (dtMs / 1000)

            ( tx, ty ) =
                model.targetMouse

            ( sx, sy ) =
                model.smoothMouse

            follow =
                1 - e ^ (-dt / 0.07)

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

            nextStirs =
                model.stirs
                    |> List.map (\s -> { s | age = s.age + dt })
                    |> List.filter (\s -> s.age < stirDuration)

            nextTime =
                if motionEnabled then
                    model.time + dt

                else
                    model.time

            nextIntro =
                min 1.0 (model.intro + dt / 0.92)

            nextCharge =
                if model.dragging then
                    min 1.0 (model.charge + dt / 0.55)

                else
                    let
                        decayed =
                            model.charge * (e ^ (-dt / 0.16))
                    in
                    if decayed < 0.002 then
                        0.0

                    else
                        decayed

            nextChargePos =
                if model.dragging then
                    nextSmooth

                else
                    model.chargePos
        in
        { model
            | time = nextTime
            , intro = nextIntro
            , smoothMouse = nextSmooth
            , charge = nextCharge
            , chargePos = nextChargePos
            , presence =
                if nextPresence < 0.002 && not model.hovering then
                    0

                else
                    nextPresence
            , ripples = nextRipples
            , stirs = nextStirs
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


rippleAt : Int -> List Ripple -> Vec3
rippleAt index list =
    case List.drop index list |> List.head of
        Just r ->
            vec3 r.x r.y r.age

        Nothing ->
            vec3 0.5 0.5 -1.0


rippleStrengthVec : List Ripple -> Vec4
rippleStrengthVec list =
    let
        strengthAt idx =
            case List.drop idx list |> List.head of
                Just r ->
                    r.strength

                Nothing ->
                    0.0
    in
    vec4 (strengthAt 0) (strengthAt 1) (strengthAt 2) (strengthAt 3)


stirAt : Int -> List Stir -> Vec4
stirAt index list =
    case List.drop index list |> List.head of
        Just s ->
            vec4 s.x s.y s.vx s.age

        Nothing ->
            vec4 0.5 0.5 0.0 -1.0


stirVyVec : List Stir -> Vec4
stirVyVec list =
    let
        vyAt idx =
            case List.drop idx list |> List.head of
                Just s ->
                    s.vy

                Nothing ->
                    0.0
    in
    vec4 (vyAt 0) (vyAt 1) (vyAt 2) (vyAt 3)


view : Theme -> Model -> Html Msg
view theme model =
    let
        ( mx, my ) =
            model.smoothMouse

        entities =
            case model.texture of
                Just tex ->
                    [ WebGL.entity
                        vertexShader
                        fragmentShader
                        quadMesh
                        { uTime = model.time
                        , uResolution = vec2 128 128
                        , uMouse = vec2 mx my
                        , uPresence = model.presence
                        , uCharge = model.charge
                        , uRipple0 = rippleAt 0 model.ripples
                        , uRipple1 = rippleAt 1 model.ripples
                        , uRipple2 = rippleAt 2 model.ripples
                        , uRipple3 = rippleAt 3 model.ripples
                        , uRippleStrength = rippleStrengthVec model.ripples
                        , uStir0 = stirAt 0 model.stirs
                        , uStir1 = stirAt 1 model.stirs
                        , uStir2 = stirAt 2 model.stirs
                        , uStir3 = stirAt 3 model.stirs
                        , uStirVy = stirVyVec model.stirs
                        , uIsLight = Theme.isLightFloat theme
                        , uIntro = model.intro
                        , uMask = tex
                        }
                    ]

                Nothing ->
                    []
    in
    WebGL.toHtmlWith
        [ WebGL.alpha True ]
        [ Attr.width 128
        , Attr.height 128
        , Attr.attribute "role" "img"
        , Attr.attribute "aria-label" "Interactive dithered portrait of Alaa El-Samouly"
        , Attr.class "block size-20 sm:size-28 shrink-0 cursor-crosshair select-none touch-manipulation"
        , Events.on "pointermove" (pointerDecoder PointerMove)
        , Events.on "pointerleave" (Decode.succeed PointerLeave)
        , Events.on "pointerdown" (pointerDecoder PointerDown)
        , Events.on "pointerup" (Decode.succeed PointerUp)
        , Events.on "pointercancel" (Decode.succeed PointerUp)
        ]
        entities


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
    , uCharge : Float
    , uRipple0 : Vec3
    , uRipple1 : Vec3
    , uRipple2 : Vec3
    , uRipple3 : Vec3
    , uRippleStrength : Vec4
    , uStir0 : Vec4
    , uStir1 : Vec4
    , uStir2 : Vec4
    , uStir3 : Vec4
    , uStirVy : Vec4
    , uIsLight : Float
    , uIntro : Float
    , uMask : Texture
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
        uniform float uCharge;
        uniform vec3 uRipple0;
        uniform vec3 uRipple1;
        uniform vec3 uRipple2;
        uniform vec3 uRipple3;
        uniform vec4 uRippleStrength;
        uniform vec4 uStir0;
        uniform vec4 uStir1;
        uniform vec4 uStir2;
        uniform vec4 uStir3;
        uniform vec4 uStirVy;
        uniform float uIsLight;
        uniform float uIntro;
        uniform sampler2D uMask;

        float bayer2(vec2 a) {
            a = floor(a);
            return fract(a.x * 0.5 + a.y * a.y * 0.75);
        }

        float bayer4(vec2 a) {
            return bayer2(0.5 * a) * 0.25 + bayer2(a);
        }

        float bayer8(vec2 a) {
            return bayer4(0.5 * a) * 0.25 + bayer2(a);
        }

        vec3 paletteSample(float t) {
            vec3 c1 = vec3(0.169, 0.333, 0.702);    // #2b55b3 oceania
            vec3 c2 = vec3(0.545, 0.459, 1.000);    // #8b75ff hazy violet
            vec3 c3 = vec3(1.000, 0.310, 0.749);    // #ff4fbf pony pink
            vec3 c4 = vec3(1.000, 0.596, 0.353);    // #ff985a tang coral
            vec3 c5 = vec3(0.361, 0.875, 0.918);    // #5cdfea lichen cyan
            vec3 c6 = vec3(0.071, 0.780, 0.561);    // #12c78f guac emerald

            float s = fract(t) * 6.0;
            if (s < 1.0) return mix(c1, c2, s);
            if (s < 2.0) return mix(c2, c3, s - 1.0);
            if (s < 3.0) return mix(c3, c4, s - 2.0);
            if (s < 4.0) return mix(c4, c5, s - 3.0);
            if (s < 5.0) return mix(c5, c6, s - 4.0);
            return mix(c6, c1, s - 5.0);
        }

        void applyRipple(vec3 rip, float strength, vec2 uv, inout float totalRing, inout float ringPhase, inout vec2 totalPush) {
            float age = rip.z;
            if (age < 0.0 || age >= 1.4) {
                return;
            }
            vec2 rDiff = uv - rip.xy;
            float rDist = length(rDiff);
            float life = age / 1.4;
            float fade = (1.0 - life) * (1.0 - life);
            float radius = age * 0.82;
            float ring = exp(-pow((rDist - radius) / 0.08, 2.0)) * fade * strength;
            totalRing += ring;
            ringPhase += ring * (life * 1.15 + rDist * 0.85);
            totalPush += normalize(rDiff + 0.0001) * ring * 0.036;
        }

        void applyStir(vec4 stir, float vy, vec2 uv, inout vec2 flow) {
            float age = stir.w;
            if (age < 0.0 || age >= 0.9) {
                return;
            }
            float life = age / 0.9;
            float decay = (1.0 - life) * (1.0 - life);
            vec2 d = uv - stir.xy;
            float dist = length(d);
            float radius = 0.21 + 0.07 * life;
            float env = exp(-(dist * dist) / (2.0 * radius * radius)) * decay;

            vec2 vel = vec2(stir.z, vy);
            float speed = length(vel);
            vec2 tangent = vec2(-d.y, d.x) / (dist + 0.045);

            // Dipole vortex curl + advective ink wake along the pointer trail
            float curlCross = clamp((vel.x * d.y - vel.y * d.x) * 9.0, -1.0, 1.0);
            float vortex = curlCross * (0.036 + speed * 0.24) + speed * 0.16;
            vec2 drag = -vel * (0.45 + 0.25 * sin(life * 3.14159));

            flow += (drag + tangent * vortex) * env;
        }

        void main() {
            float pixelSize = 2.0;
            vec2 cell = floor(gl_FragCoord.xy / pixelSize);
            vec2 uv = (cell * pixelSize + 0.5 * pixelSize) / uResolution;

            vec2 diff = uv - uMouse;
            float dist = length(diff);
            float ang = atan(diff.y, diff.x);
            float lobe = 1.0 + 0.14 * sin(ang * 5.0 + uTime * 2.2) + 0.09 * cos(ang * 3.0 - uTime * 1.6);
            float touch = uPresence * (1.0 - smoothstep(0.0, 0.46, dist));

            // Liquid ferrofluid meniscus + swirl around cursor
            vec2 dir = normalize(diff + 0.0001);
            vec2 repel = -dir * touch * 0.042 * lobe;
            vec2 swirl = vec2(-diff.y, diff.x) * touch * 0.20;
            vec2 ferroWave = dir * sin(dist * 22.0 - uTime * 4.4) * 0.018 * touch;

            // Hold-to-charge gravity well pinch + quantized Charmtone ring
            vec2 pinch = vec2(0.0);
            float chargeRing = 0.0;
            if (uCharge > 0.005) {
                pinch = dir * uCharge * 0.048 * exp(-dist * dist * 10.0);
                float wellRadius = 0.048 + (1.0 - uCharge) * 0.072;
                chargeRing = exp(-pow((dist - wellRadius) / 0.022, 2.0)) * uCharge;
            }

            // 4-sample damped pointer stir trail
            vec2 stirFlow = vec2(0.0);
            applyStir(uStir0, uStirVy.x, uv, stirFlow);
            applyStir(uStir1, uStirVy.y, uv, stirFlow);
            applyStir(uStir2, uStirVy.z, uv, stirFlow);
            applyStir(uStir3, uStirVy.w, uv, stirFlow);

            // 4 concurrent independent click ripples
            float clickRing = 0.0;
            float ringPhase = 0.0;
            vec2 clickPush = vec2(0.0);
            applyRipple(uRipple0, uRippleStrength.x, uv, clickRing, ringPhase, clickPush);
            applyRipple(uRipple1, uRippleStrength.y, uv, clickRing, ringPhase, clickPush);
            applyRipple(uRipple2, uRippleStrength.z, uv, clickRing, ringPhase, clickPush);
            applyRipple(uRipple3, uRippleStrength.w, uv, clickRing, ringPhase, clickPush);

            vec2 sampleUv = clamp(uv + repel + swirl + ferroWave + pinch + clickPush + stirFlow, 0.0, 1.0);
            vec4 tex = texture2D(uMask, sampleUv);

            // Gentle arched Bayer fade anchored right at the jacket hem
            float xEdge = abs(uv.x - 0.5) * 2.0;
            float hemStart = 0.09 + 0.07 * pow(xEdge, 1.7);
            float bottomArc = smoothstep(hemStart, hemStart + 0.085, uv.y);
            float radial = 1.0 - smoothstep(0.36, 0.50, length(uv - vec2(0.5, 0.5)));

            float stirEnergy = clamp(length(stirFlow) * 3.2, 0.0, 1.0);
            float introEase = uIntro * uIntro * (3.0 - 2.0 * uIntro);
            float introY = introEase * 1.28;
            float introWave = 1.0 - smoothstep(introY - 0.28, introY, uv.y);
            float introEdge = introWave * (1.0 - introWave) * 4.0 * (1.0 - step(1.0, uIntro));

            float field = clamp(
                (tex.a * bottomArc
                    + touch * 0.18 * lobe * radial
                    + stirEnergy * 0.16 * radial
                    + clickRing * 0.48 * radial
                    + chargeRing * 0.52 * radial
                ) * introWave
                    + introEdge * (0.26 + 0.34 * tex.a) * radial,
                0.0,
                1.0
            );

            float threshold = bayer8(cell);
            float density = floor(field * 4.0 + threshold) / 4.0;

            if (density <= 0.02) {
                gl_FragColor = vec4(0.0, 0.0, 0.0, 0.0);
            } else {
                vec3 darkBg = vec3(0.0196, 0.0196, 0.0196);
                vec3 lightBg = vec3(0.961, 0.957, 0.941);
                vec3 bg = mix(darkBg, lightBg, uIsLight);

                vec3 avatarRgb = mix(tex.rgb * 0.94 + vec3(0.055, 0.055, 0.075), tex.rgb, uIsLight);

                float chargePhase = chargeRing * (ang * 0.15915 + uCharge * 0.65 - uTime * 0.25);
                float effectEnergy = clickRing + chargeRing;
                float ringWeight = max(effectEnergy, 0.0001);
                float spectrumCoord = uv.x * 0.35 + ((ringPhase + chargePhase) / ringWeight) * clamp(effectEnergy, 0.0, 1.0) + stirEnergy * 0.25 + introEdge * 0.45 + uTime * 0.04;
                vec3 charm = paletteSample(spectrumCoord);

                // Keep true face crisp & legible inside silhouette; tint ripple/stir/charge/intro halos in Charmtone
                float insideSilhouette = smoothstep(0.16, 0.46, tex.a);
                float rippleShimmer = clamp(clickRing * 0.24 + stirEnergy * 0.14 + chargeRing * 0.52 + introEdge * 0.65, 0.0, 0.70);
                vec3 insideFg = mix(avatarRgb, charm, rippleShimmer);
                vec3 fg = mix(charm, insideFg, insideSilhouette);

                float a = smoothstep(0.02, 0.26, density);
                gl_FragColor = vec4(mix(bg, fg, density) * a, a);
            }
        }
    |]

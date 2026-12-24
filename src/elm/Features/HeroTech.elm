module Features.HeroTech exposing
    ( Model
    , Msg(..)
    , Tech(..)
    , init
    , isAnimating
    , setReducedMotion
    , tick
    , update
    , view
    )

import Bytes exposing (Endianness(..))
import Bytes.Decode as BytesDecode
import Data.Theme as Theme exposing (Theme)
import Dict exposing (Dict)
import Html exposing (Html, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Http
import Json.Decode as Decode
import Math.Matrix4 as Mat4 exposing (Mat4)
import Math.Vector2 as Vec2 exposing (Vec2, vec2)
import Math.Vector3 exposing (Vec3, vec3)
import WebGL exposing (Mesh, Shader)
import WebGL.Settings as Settings
import WebGL.Settings.DepthTest as DepthTest


type Tech
    = Go
    | Elm
    | Nuxt
    | Vue
    | Next
    | React
    | Softy
    | Lifan


type alias Sample =
    { source : Vec3
    , target : Vec3
    , sourceNormal : Vec3
    , targetNormal : Vec3
    , color : Vec3
    }


type alias MeshData =
    { vertices : List Sample
    , faces : List ( Int, Int, Int )
    }


type alias Model =
    { active : Maybe Tech
    , progress : Float
    , targetProgress : Float
    , rotation : Vec2
    , targetRotation : Vec2
    , time : Float
    , reducedMotion : Bool
    , meshes : Dict String (Mesh Vertex)
    , loading : Dict String Bool
    }


type Msg
    = Hover Tech Bool
    | PointerMove Tech Float Float
    | PointerLeave Tech
    | MeshLoaded Tech (Result Http.Error MeshData)


type alias Vertex =
    { source : Vec3
    , target : Vec3
    , sourceNormal : Vec3
    , targetNormal : Vec3
    , color : Vec3
    , seed : Float
    }


type alias Uniforms =
    { uProgress : Float
    , uTime : Float
    , uScale : Float
    , uProjection : Mat4
    , uView : Mat4
    , uModel : Mat4
    , uSourceColor : Vec3
    , uOutline : Float
    }


init : Bool -> Model
init reducedMotion =
    { active = Nothing
    , progress = 0
    , targetProgress = 0
    , rotation = vec2 0 0
    , targetRotation = vec2 0 0
    , time = 0
    , reducedMotion = reducedMotion
    , meshes = Dict.empty
    , loading = Dict.empty
    }


techName : Tech -> String
techName tech =
    case tech of
        Go ->
            "go"

        Elm ->
            "elm"

        Nuxt ->
            "nuxt"

        Vue ->
            "vue"

        Next ->
            "next"

        React ->
            "react"

        Softy ->
            "softy"

        Lifan ->
            "lifan"


techLabel : Tech -> String
techLabel tech =
    case tech of
        Go ->
            "Go"

        Elm ->
            "Elm"

        Nuxt ->
            "Nuxt"

        Vue ->
            "Vue"

        Next ->
            "Next.js"

        React ->
            "React"

        Softy ->
            "✦"

        Lifan ->
            "Lifan\u{00A0}KPV150"


defaultRotation : Tech -> Vec2
defaultRotation tech =
    case tech of
        Go ->
            vec2 0.08 -0.25

        Elm ->
            vec2 0.22 -0.35

        Nuxt ->
            vec2 0.35 -0.45

        Vue ->
            vec2 0.15 -0.35

        Next ->
            vec2 0.18 -0.35

        React ->
            vec2 0.12 -0.45

        Softy ->
            vec2 0.08 -0.18

        Lifan ->
            vec2 0.16 -0.42


modelScale : Tech -> Float
modelScale tech =
    case tech of
        Go ->
            0.021

        Elm ->
            0.021

        Nuxt ->
            0.019

        Vue ->
            0.023

        Next ->
            0.021

        React ->
            0.021

        Softy ->
            0.021

        Lifan ->
            0.022


vertex : Int -> Sample -> Vertex
vertex index sample =
    { source = sample.source
    , target = sample.target
    , sourceNormal = sample.sourceNormal
    , targetNormal = sample.targetNormal
    , color = sample.color
    , seed = toFloat (modBy 101 index) / 101
    }


buildMesh : MeshData -> Mesh Vertex
buildMesh meshData =
    WebGL.indexedTriangles (List.indexedMap vertex meshData.vertices) meshData.faces


vec3Decoder : BytesDecode.Decoder Vec3
vec3Decoder =
    BytesDecode.map3 vec3
        (BytesDecode.float32 BE)
        (BytesDecode.float32 BE)
        (BytesDecode.float32 BE)


sampleDecoder : BytesDecode.Decoder Sample
sampleDecoder =
    BytesDecode.map5
        (\source target sourceNormal targetNormal color ->
            { source = source
            , target = target
            , sourceNormal = sourceNormal
            , targetNormal = targetNormal
            , color = color
            }
        )
        vec3Decoder
        vec3Decoder
        vec3Decoder
        vec3Decoder
        vec3Decoder


listStep : BytesDecode.Decoder a -> ( Int, List a ) -> BytesDecode.Decoder (BytesDecode.Step ( Int, List a ) (List a))
listStep decoder ( remaining, values ) =
    if remaining <= 0 then
        BytesDecode.succeed (BytesDecode.Done (List.reverse values))

    else
        BytesDecode.map
            (\value -> BytesDecode.Loop ( remaining - 1, value :: values ))
            decoder


listDecoder : Int -> BytesDecode.Decoder a -> BytesDecode.Decoder (List a)
listDecoder count decoder =
    BytesDecode.loop ( count, [] ) (listStep decoder)


faceDecoder : BytesDecode.Decoder ( Int, Int, Int )
faceDecoder =
    BytesDecode.map3 (\a b c -> ( a, b, c ))
        (BytesDecode.unsignedInt32 BE)
        (BytesDecode.unsignedInt32 BE)
        (BytesDecode.unsignedInt32 BE)


meshDecoder : BytesDecode.Decoder MeshData
meshDecoder =
    BytesDecode.map3 (\version vertexCount faceCount -> ( version, vertexCount, faceCount ))
        (BytesDecode.unsignedInt32 BE)
        (BytesDecode.unsignedInt32 BE)
        (BytesDecode.unsignedInt32 BE)
        |> BytesDecode.andThen
            (\( version, vertexCount, faceCount ) ->
                if version == 2 then
                    BytesDecode.map2 MeshData
                        (listDecoder vertexCount sampleDecoder)
                        (listDecoder faceCount faceDecoder)

                else
                    BytesDecode.fail
            )


loadMesh : Tech -> Cmd Msg
loadMesh tech =
    Http.get
        { url = "/morphs/" ++ techName tech ++ ".bin"
        , expect = Http.expectBytes (MeshLoaded tech) meshDecoder
        }


setReducedMotion : Bool -> Model -> Model
setReducedMotion reducedMotion model =
    { model
        | reducedMotion = reducedMotion
        , progress =
            if reducedMotion then
                model.targetProgress

            else
                model.progress
        , active =
            if reducedMotion && model.targetProgress == 0 then
                Nothing

            else
                model.active
        , rotation =
            if reducedMotion then
                model.targetRotation

            else
                model.rotation
    }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Hover tech isHovered ->
            if isHovered then
                let
                    name =
                        techName tech

                    isCurrent =
                        model.active == Just tech

                    rotation =
                        if isCurrent then
                            model.rotation

                        else
                            defaultRotation tech

                    needsLoad =
                        not (Dict.member name model.meshes)
                            && not (Dict.get name model.loading |> Maybe.withDefault False)

                    nextModel =
                        { model
                            | active = Just tech
                            , targetProgress = 1
                            , progress =
                                if model.reducedMotion then
                                    1

                                else if isCurrent then
                                    model.progress

                                else
                                    0
                            , rotation = rotation
                            , targetRotation =
                                if isCurrent then
                                    model.targetRotation

                                else
                                    rotation
                            , loading =
                                if needsLoad then
                                    Dict.insert name True model.loading

                                else
                                    model.loading
                        }
                in
                ( nextModel
                , if needsLoad then
                    loadMesh tech

                  else
                    Cmd.none
                )

            else if model.active == Just tech then
                ( { model
                    | targetProgress = 0
                    , progress =
                        if model.reducedMotion then
                            0

                        else
                            model.progress
                    , active =
                        if model.reducedMotion then
                            Nothing

                        else
                            model.active
                  }
                , Cmd.none
                )

            else
                ( model, Cmd.none )

        MeshLoaded tech result ->
            let
                name =
                    techName tech

                nextLoading =
                    Dict.insert name False model.loading
            in
            case result of
                Ok meshData ->
                    ( { model
                        | meshes = Dict.insert name (buildMesh meshData) model.meshes
                        , loading = nextLoading
                        , progress =
                            if model.active == Just tech && model.targetProgress == 1 && model.reducedMotion then
                                1

                            else
                                model.progress
                      }
                    , Cmd.none
                    )

                Err _ ->
                    ( { model
                        | loading = nextLoading
                        , active =
                            if model.active == Just tech then
                                Nothing

                            else
                                model.active
                        , targetProgress = 0
                      }
                    , Cmd.none
                    )

        PointerMove tech x y ->
            ( if model.active == Just tech then
                { model | targetRotation = vec2 (0.08 + y * 0.35) (x * 0.65 - 0.325) }

              else
                model
            , Cmd.none
            )

        PointerLeave tech ->
            ( if model.active == Just tech then
                { model | targetRotation = defaultRotation tech }

              else
                model
            , Cmd.none
            )


moveToward : Float -> Float -> Float -> Float
moveToward target step current =
    if current < target then
        min target (current + step)

    else
        max target (current - step)


isReady : Model -> Bool
isReady model =
    case model.active of
        Just tech ->
            Dict.member (techName tech) model.meshes

        Nothing ->
            False


tick : Bool -> Float -> Model -> Model
tick motionEnabled dtMs model =
    if not (isReady model) then
        model

    else
        let
            dt =
                min 50 dtMs

            nextProgress =
                moveToward model.targetProgress (dt / 480) model.progress

            follow =
                if model.reducedMotion then
                    1

                else
                    1 - e ^ (-dt / 90)

            rotateComponent current target =
                current + (target - current) * follow

            nextRotation =
                vec2
                    (rotateComponent (Vec2.getX model.rotation) (Vec2.getX model.targetRotation))
                    (rotateComponent (Vec2.getY model.rotation) (Vec2.getY model.targetRotation))
        in
        { model
            | progress = nextProgress
            , active =
                if nextProgress == 0 && model.targetProgress == 0 then
                    Nothing

                else
                    model.active
            , rotation = nextRotation
            , time =
                if motionEnabled && not model.reducedMotion then
                    model.time + dt / 1000

                else
                    model.time
        }


isAnimating : Model -> Bool
isAnimating model =
    model.active /= Nothing


modelMatrix : Model -> Mat4
modelMatrix model =
    let
        idle =
            sin (model.time * 0.7) * 0.18

        bob =
            sin (model.time * 1.8) * 0.06
    in
    Mat4.identity
        |> Mat4.rotate (Vec2.getX model.rotation + sin (model.time * 1.3) * 0.05) (vec3 1 0 0)
        |> Mat4.rotate (Vec2.getY model.rotation + idle) (vec3 0 1 0)
        |> Mat4.translate3 0 bob 0


uniforms : Theme -> Tech -> Model -> Uniforms
uniforms theme tech model =
    { uProgress =
        let
            p =
                model.progress
        in
        p * p * (3 - 2 * p)
    , uTime = model.time
    , uScale = modelScale tech
    , uProjection = Mat4.makePerspective 35 (170 / 102) 0.1 100
    , uView = Mat4.identity |> Mat4.translate3 0 0 -5
    , uModel = modelMatrix model
    , uSourceColor =
        if Theme.isLightFloat theme > 0.5 then
            vec3 0.05 0.05 0.05

        else
            vec3 0.95 0.95 0.95
    , uOutline = 0
    }


vertexShader : Shader Vertex Uniforms { vColor : Vec3, vNormal : Vec3, vPosition : Vec3, vSeed : Float }
vertexShader =
    [glsl|
        attribute vec3 source;
        attribute vec3 target;
        attribute vec3 sourceNormal;
        attribute vec3 targetNormal;
        attribute vec3 color;
        attribute float seed;

        uniform float uProgress;
        uniform float uTime;
        uniform float uScale;
        uniform mat4 uProjection;
        uniform mat4 uView;
        uniform mat4 uModel;
        uniform vec3 uSourceColor;
        uniform float uOutline;

        varying vec3 vColor;
        varying vec3 vNormal;
        varying vec3 vPosition;
        varying float vSeed;

        void main() {
            vec3 normal = normalize(mix(sourceNormal, targetNormal, uProgress));
            vec3 position = mix(source, target, uProgress);
            float boil = floor(uTime * 6.0);
            float rough = sin(position.x * 0.21 + position.y * 0.19 + seed * 6.283 + boil * 1.13) * 0.55
                + sin(position.z * 0.17 - position.x * 0.11 - boil * 0.87) * 0.45;
            position += normal * uOutline * (1.28 + rough * 0.34);
            vec4 world = uModel * vec4(position * uScale, 1.0);
            vec4 view = uView * world;
            gl_Position = uProjection * view;
            vColor = mix(uSourceColor, color, smoothstep(0.12, 0.72, uProgress));
            vNormal = normalize(mat3(uModel[0].xyz, uModel[1].xyz, uModel[2].xyz) * normal);
            vPosition = position;
            vSeed = seed;
        }
    |]


fragmentShader : Shader {} Uniforms { vColor : Vec3, vNormal : Vec3, vPosition : Vec3, vSeed : Float }
fragmentShader =
    [glsl|
        precision highp float;

        uniform float uTime;
        uniform float uOutline;

        varying vec3 vColor;
        varying vec3 vNormal;
        varying vec3 vPosition;
        varying float vSeed;

        float hash21(vec2 p) {
            vec3 q = fract(vec3(p.xyx) * 0.1031);
            q += dot(q, q.yzx + 33.33);
            return fract((q.x + q.y) * q.z);
        }

        float vnoise(vec2 p) {
            vec2 i = floor(p);
            vec2 f = fract(p);
            vec2 u = f * f * (3.0 - 2.0 * f);
            return mix(
                mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
                mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
                u.y
            );
        }

        void main() {
            float boil = floor(uTime * 6.0);
            vec2 boilShift = vec2(boil * 17.3, boil * 31.7);
            vec2 frag = gl_FragCoord.xy;
            vec2 obj = vPosition.xy * 0.22 + vec2(vPosition.z * 0.09, -vPosition.z * 0.07);

            // Rough paper tooth (fine granular noise)
            float toothFine = vnoise(frag * 0.92 + boilShift * 0.17);
            float toothCoarse = vnoise(frag * 0.42 + obj * 0.35);
            float paperTooth = toothFine * 0.62 + toothCoarse * 0.38;

            // Organic hand-drawn wax crayon strokes (stretched, wobbly noise)
            float wobble = (vnoise(frag * 0.07 + obj * 0.25) - 0.5) * 3.2;
            vec2 p1 = vec2(
                frag.x * 0.82 + frag.y * 0.57 + wobble,
                -frag.x * 0.57 + frag.y * 0.82
            ) + obj * 1.4;
            float strokePrimary = vnoise(vec2(p1.x * 0.14, p1.y * 0.62) + boilShift * 0.09);

            vec2 p2 = vec2(
                frag.x * 0.90 - frag.y * 0.44 - wobble * 0.7,
                frag.x * 0.44 + frag.y * 0.90
            ) + obj * 1.1;
            float strokeCross = vnoise(vec2(p2.x * 0.16, p2.y * 0.54) - boilShift * 0.07);

            if (uOutline > 0.5) {
                float edgeGrain = paperTooth * 0.65 + strokePrimary * 0.35;
                if (edgeGrain < 0.16) {
                    discard;
                }
                vec3 ink = mix(vec3(0.11, 0.095, 0.09), vColor * 0.28, 0.32);
                ink *= 0.82 + 0.30 * edgeGrain;
                gl_FragColor = vec4(ink, 1.0);
            } else {
                vec3 normal = normalize(vNormal);
                // Soft, front-centered light: no harsh side glare or dark 300-degree shadow
                float ndl = clamp(dot(normal, normalize(vec3(0.06, 0.24, 0.97))) * 0.5 + 0.5, 0.0, 1.0);
                // Gentle 2-band crayon pressure shading
                float bandA = smoothstep(0.32, 0.54, ndl);
                float bandB = smoothstep(0.66, 0.86, ndl);
                float pressure = 0.85 + 0.11 * bandA + 0.05 * bandB;

                // Wax density: pigment catches raised paper bumps and skips tiny valleys
                float wax = smoothstep(0.16, 0.84, strokePrimary * 0.56 + paperTooth * 0.44);
                float luma = dot(vColor, vec3(0.299, 0.587, 0.114));
                vec3 richPigment = mix(vec3(luma), vColor, 1.12);
                vec3 chalkyTooth = mix(vColor, vec3(0.98, 0.96, 0.91), 0.16);

                // Base waxy fill with visible crayon grain
                vec3 crayon = mix(chalkyTooth, richPigment, 0.48 + 0.52 * wax);
                crayon *= pressure;

                // Subtle colored cross-hatch strokes in softer lower-pressure areas
                float shadowMask = 1.0 - smoothstep(0.38, 0.70, ndl);
                float hatchStroke = smoothstep(0.56, 0.82, strokeCross) * smoothstep(0.35, 0.75, paperTooth);
                vec3 deeperCrayon = richPigment * 0.76;
                crayon = mix(crayon, deeperCrayon, shadowMask * hatchStroke * 0.28);

                // Fine dry-wax stipple variation
                crayon *= 0.93 + 0.11 * toothFine;
                gl_FragColor = vec4(clamp(crayon, 0.0, 1.0), 1.0);
            }
        }
    |]


smoothStep : Float -> Float -> Float -> Float
smoothStep edge0 edge1 value =
    let
        t =
            clamp 0 1 ((value - edge0) / (edge1 - edge0))
    in
    t * t * (3 - 2 * t)


view : Theme -> Tech -> Model -> Html Msg
view theme tech model =
    let
        name =
            techName tech

        isActive =
            model.active == Just tech

        hasMesh =
            Dict.member name model.meshes

        progress =
            if isActive then
                model.progress

            else
                0

        canvasOpacity =
            smoothStep 0.03 0.36 progress

        wordOpacity =
            1 - smoothStep 0.02 0.26 progress

        state =
            if isActive && not hasMesh then
                "loading"

            else if isActive then
                if model.targetProgress == 1 then
                    "active"

                else
                    "returning"

            else
                "idle"

        canvasNode =
            if isActive && hasMesh then
                case Dict.get name model.meshes of
                    Just mesh ->
                        let
                            sceneUniforms =
                                uniforms theme tech { model | progress = progress }
                        in
                        WebGL.toHtmlWith
                            [ WebGL.alpha True, WebGL.antialias, WebGL.depth 1 ]
                            [ Attr.width 170
                            , Attr.height 102
                            , Attr.class "hero-morph-canvas"
                            , Attr.style "opacity" (String.fromFloat canvasOpacity)
                            , Attr.attribute "aria-hidden" "true"
                            , Attr.attribute "focusable" "false"
                            ]
                            [ WebGL.entity vertexShader fragmentShader mesh sceneUniforms
                            , WebGL.entityWith
                                [ DepthTest.less { write = False, near = 0, far = 1 }, Settings.cullFace Settings.front ]
                                vertexShader
                                fragmentShader
                                mesh
                                { sceneUniforms | uOutline = 1.35 }
                            ]

                    Nothing ->
                        text ""

            else
                text ""
    in
    span
        [ Attr.class ("hero-morph hero-morph-" ++ name)
        , Attr.attribute "data-morph" name
        , Attr.attribute "data-morph-state" state
        , Attr.attribute "data-morph-progress" (String.fromFloat progress)
        , Attr.attribute "translate" "no"
        , Events.on "hero-morph-hover" (Decode.map (Hover tech) (Decode.at [ "detail", "hovered" ] Decode.bool))
        , Events.on "hero-morph-pointer"
            (Decode.map2 (PointerMove tech)
                (Decode.at [ "detail", "x" ] Decode.float)
                (Decode.at [ "detail", "y" ] Decode.float)
            )
        , Events.on "hero-morph-pointer-leave" (Decode.succeed (PointerLeave tech))
        ]
        [ span
            [ Attr.class "hero-morph-word"
            , Attr.style "opacity" (String.fromFloat wordOpacity)
            ]
            [ text (techLabel tech) ]
        , canvasNode
        ]

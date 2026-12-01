module Effects.TocWingMorph exposing
    ( BlurEdge(..)
    , Model
    , WingSide(..)
    , init
    , isAnimating
    , progress
    , rightWingClipPath
    , rightWingPath
    , setOpen
    , tick
    , viewProgressiveBlur
    , viewWing
    , wingClipPath
    , wingPath
    )

import Html exposing (Html, div)
import Html.Attributes as Attr
import Svg exposing (path, svg)
import Svg.Attributes as SvgAttr


type WingSide
    = LeftWing
    | RightWing


type BlurEdge
    = TopBlur
    | BottomBlur


type alias Model =
    { value : Float
    , velocity : Float
    , target : Float
    }


openStiffness : Float
openStiffness =
    300


openDamping : Float
openDamping =
    26.5


closeStiffness : Float
closeStiffness =
    440


closeDamping : Float
closeDamping =
    42


settleThreshold : Float
settleThreshold =
    0.0025


wingWidth : Float
wingWidth =
    216


wingHeight : Float
wingHeight =
    384


filletMax : Float
filletMax =
    24


radiusMax : Float
radiusMax =
    28


cornerSteps : Int
cornerSteps =
    10


init : Bool -> Bool -> Model
init _ initiallyOpen =
    let
        v =
            if initiallyOpen then
                1.0

            else
                0.0
    in
    { value = v
    , velocity = 0.0
    , target = v
    }


setOpen : Bool -> Bool -> Model -> Model
setOpen prefersReduced isOpen model =
    let
        nextTarget =
            if isOpen then
                1.0

            else
                0.0
    in
    if prefersReduced then
        { value = nextTarget, velocity = 0.0, target = nextTarget }

    else if model.target == nextTarget then
        model

    else
        { model | target = nextTarget }


isAnimating : Model -> Bool
isAnimating model =
    abs (model.value - model.target) >= settleThreshold
        || abs model.velocity >= settleThreshold


progress : Model -> Float
progress model =
    clamp 0.0 1.08 model.value


tick : Float -> Model -> Model
tick dtMs model =
    if not (isAnimating model) then
        { model | value = model.target, velocity = 0.0 }

    else
        let
            dt =
                clamp 0.001 0.05 (dtMs / 1000.0)

            subSteps =
                max 1 (ceiling (dt / 0.004))

            h =
                dt / toFloat subSteps

            ( k, c ) =
                if model.target < 0.5 then
                    ( closeStiffness, closeDamping )

                else
                    ( openStiffness, openDamping )

            stepLoop remaining val vel =
                if remaining <= 0 then
                    ( val, vel )

                else
                    let
                        accel =
                            -k * (val - model.target) - c * vel

                        nextVel =
                            vel + accel * h

                        nextVal =
                            val + nextVel * h
                    in
                    stepLoop (remaining - 1) nextVal nextVel

            ( finalVal, finalVel ) =
                stepLoop subSteps model.value model.velocity
        in
        if abs (finalVal - model.target) < settleThreshold && abs finalVel < settleThreshold then
            { model | value = model.target, velocity = 0.0 }

        else
            { model | value = finalVal, velocity = finalVel }


fmt : Float -> String
fmt val =
    String.fromFloat (toFloat (round (val * 100)) / 100)


pt : Float -> Float -> String
pt x y =
    fmt x ++ " " ++ fmt y


concaveFillet : Float -> Float -> Float -> Float -> Float -> Float -> String
concaveFillet x0 y0 cx cy x1 y1 =
    let
        k =
            0.62

        cp1x =
            x0 + (cx - x0) * k

        cp1y =
            y0 + (cy - y0) * k

        cp2x =
            x1 + (cx - x1) * k

        cp2y =
            y1 + (cy - y1) * k
    in
    "C " ++ pt cp1x cp1y ++ ", " ++ pt cp2x cp2y ++ ", " ++ pt x1 y1


squircleCorner : Float -> Float -> Float -> Float -> Int -> List String
squircleCorner cx cy rx ry quadrant =
    if rx < 0.05 || ry < 0.05 then
        []

    else
        let
            ( sx, sy ) =
                case quadrant of
                    0 ->
                        ( 1, -1 )

                    1 ->
                        ( 1, 1 )

                    2 ->
                        ( -1, 1 )

                    _ ->
                        ( -1, -1 )

            isOdd =
                modBy 2 quadrant == 1

            stepPoint i =
                let
                    t =
                        (toFloat i / toFloat cornerSteps) * (pi / 2)

                    ( u, v ) =
                        if isOdd then
                            ( cos t, sin t )

                        else
                            ( sin t, cos t )
                in
                "L " ++ pt (cx + sx * rx * sqrt u) (cy + sy * ry * sqrt v)
        in
        List.map stepPoint (List.range 1 cornerSteps)


leftWingClipPathWith : Float -> Float -> Float -> Maybe String
leftWingClipPathWith width height rawProgress =
    let
        e =
            clamp 0.0 1.08 rawProgress
    in
    if e >= 0.98 then
        Nothing

    else
        let
            w =
                width * e

            h =
                8.0 + (height - 8.0) * e

            leftInset =
                max 0.0 (width - w)

            vertInset =
                max 0.0 ((height - h) / 2.0)

            r =
                min radiusMax (min (w * 0.5) (h * 0.45))
        in
        Just
            ("inset("
                ++ fmt vertInset
                ++ "px 0px "
                ++ fmt vertInset
                ++ "px "
                ++ fmt leftInset
                ++ "px round "
                ++ fmt r
                ++ "px 0px 0px "
                ++ fmt r
                ++ "px)"
            )


wingClipPath : Float -> Maybe String
wingClipPath =
    leftWingClipPathWith wingWidth wingHeight


leftWingPathWith : Float -> Float -> Float -> String
leftWingPathWith width height rawProgress =
    let
        e =
            clamp 0.0 1.08 rawProgress
    in
    if e < 0.002 then
        ""

    else
        let
            w =
                width * e

            h =
                height * e

            cy =
                filletMax + height / 2.0

            topY =
                cy - h / 2.0

            botY =
                cy + h / 2.0

            seamX =
                width

            leftX =
                seamX - w

            fx =
                min filletMax (w * 0.5)

            fy =
                min filletMax (w * 1.4)

            rx =
                min radiusMax (max 0.0 (w - fx))

            ry =
                min radiusMax (h * 0.5)

            botJoin =
                if fx > 0.15 && fy > 0.15 then
                    [ concaveFillet seamX (botY + fy) seamX botY (seamX - fx) botY ]

                else
                    [ "L " ++ pt seamX botY ]

            topJoin =
                if fx > 0.15 && fy > 0.15 then
                    [ "L " ++ pt (seamX - fx) topY
                    , concaveFillet (seamX - fx) topY seamX topY seamX (topY - fy)
                    ]

                else
                    [ "L " ++ pt seamX topY ]

            segments =
                [ "M " ++ pt (seamX + 1) (botY + fy)
                , "L " ++ pt seamX (botY + fy)
                ]
                    ++ botJoin
                    ++ [ "L " ++ pt (leftX + rx) botY ]
                    ++ squircleCorner (leftX + rx) (botY - ry) rx ry 2
                    ++ [ "L " ++ pt leftX (topY + ry) ]
                    ++ squircleCorner (leftX + rx) (topY + ry) rx ry 3
                    ++ topJoin
                    ++ [ "L " ++ pt (seamX + 1) (topY - fy)
                       , "Z"
                       ]
        in
        String.join " " segments


wingPath : Float -> String
wingPath =
    leftWingPathWith wingWidth wingHeight


rightWingWidth : Float
rightWingWidth =
    264


rightWingHeight : Float
rightWingHeight =
    440


rightWingClipPath : Float -> Maybe String
rightWingClipPath rawProgress =
    let
        e =
            clamp 0.0 1.08 rawProgress
    in
    if e >= 0.98 then
        Nothing

    else
        let
            w =
                rightWingWidth * e

            h =
                8.0 + (rightWingHeight - 8.0) * e

            rightInset =
                max 0.0 (rightWingWidth - w)

            vertInset =
                max 0.0 ((rightWingHeight - h) / 2.0)

            r =
                min radiusMax (min (w * 0.5) (h * 0.45))
        in
        Just
            ("inset("
                ++ fmt vertInset
                ++ "px "
                ++ fmt rightInset
                ++ "px "
                ++ fmt vertInset
                ++ "px 0px round 0px "
                ++ fmt r
                ++ "px "
                ++ fmt r
                ++ "px 0px)"
            )


rightWingPath : Float -> String
rightWingPath rawProgress =
    let
        e =
            clamp 0.0 1.08 rawProgress
    in
    if e < 0.002 then
        ""

    else
        let
            w =
                rightWingWidth * e

            h =
                rightWingHeight * e

            cy =
                filletMax + rightWingHeight / 2.0

            topY =
                cy - h / 2.0

            botY =
                cy + h / 2.0

            seamX =
                0.0

            rightX =
                seamX + w

            fx =
                min filletMax (w * 0.5)

            fy =
                min filletMax (w * 1.4)

            rx =
                min radiusMax (max 0.0 (w - fx))

            ry =
                min radiusMax (h * 0.5)

            topJoin =
                if fx > 0.15 && fy > 0.15 then
                    [ concaveFillet seamX (topY - fy) seamX topY (seamX + fx) topY ]

                else
                    [ "L " ++ pt seamX topY ]

            botJoin =
                if fx > 0.15 && fy > 0.15 then
                    [ "L " ++ pt (seamX + fx) botY
                    , concaveFillet (seamX + fx) botY seamX botY seamX (botY + fy)
                    ]

                else
                    [ "L " ++ pt seamX botY ]

            segments =
                [ "M " ++ pt (seamX - 1) (topY - fy)
                , "L " ++ pt seamX (topY - fy)
                ]
                    ++ topJoin
                    ++ [ "L " ++ pt (rightX - rx) topY ]
                    ++ squircleCorner (rightX - rx) (topY + ry) rx ry 0
                    ++ [ "L " ++ pt rightX (botY - ry) ]
                    ++ squircleCorner (rightX - rx) (botY - ry) rx ry 1
                    ++ botJoin
                    ++ [ "L " ++ pt (seamX - 1) (botY + fy)
                       , "Z"
                       ]
        in
        String.join " " segments


viewWing :
    { side : WingSide
    , id : String
    , innerId : String
    , ariaLabel : String
    , morphProgress : Float
    , tintStyle : List (Html.Attribute msg)
    , overlayHtml : Html msg
    }
    -> List (Html msg)
    -> Html msg
viewWing config children =
    let
        e =
            clamp 0.0 1.08 config.morphProgress

        isVisible =
            e > 0.002

        isInteractive =
            e > 0.7

        contentAlpha =
            clamp 0.0 1.0 ((e - 0.55) / 0.42)

        isSettled =
            contentAlpha >= 0.999 && e >= 0.98

        geom =
            case config.side of
                LeftWing ->
                    { sideClass = "right-full h-[24rem] w-[216px]"
                    , svgViewBox = "0 0 216 432"
                    , svgClass = "w-[216px] h-[432px] [filter:drop-shadow(-8px_10px_20px_var(--wing-shadow-color))]"
                    , squircleClass = "toc-wing-squircle"
                    , pathD = wingPath e
                    , maybeClip = wingClipPath e
                    , slideSign = 1.0
                    }

                RightWing ->
                    { sideClass = "left-full h-[440px] w-[264px]"
                    , svgViewBox = "0 0 264 488"
                    , svgClass = "w-[264px] h-[488px] [filter:drop-shadow(8px_10px_20px_var(--wing-shadow-color))]"
                    , squircleClass = "pr-wing-squircle"
                    , pathD = rightWingPath e
                    , maybeClip = rightWingClipPath e
                    , slideSign = -1.0
                    }

        slidePx =
            (1.0 - contentAlpha) * 10.0 * geom.slideSign

        motionAttrs =
            if isSettled then
                []

            else
                [ Attr.style "opacity" (String.fromFloat contentAlpha)
                , Attr.style "transform" ("translate3d(" ++ String.fromFloat slidePx ++ "px, 0, 0)")
                ]
                    ++ (case geom.maybeClip of
                            Just clipVal ->
                                [ Attr.style "clip-path" clipVal ]

                            Nothing ->
                                []
                       )

        innerIdAttr =
            if String.isEmpty config.innerId then
                []

            else
                [ Attr.id config.innerId ]
    in
    if not isVisible then
        Html.text ""

    else
        div
            ([ Attr.id config.id
             , Attr.attribute "data-grainient-shield" "true"
             , Attr.attribute "aria-label" config.ariaLabel
             , Attr.attribute "aria-hidden"
                (if isInteractive then
                    "false"

                 else
                    "true"
                )
             , Attr.class
                ("hidden xl:flex flex-col absolute inset-y-0 my-auto z-[5] text-[var(--page-bg)] select-text "
                    ++ geom.sideClass
                    ++ " "
                    ++ (if isInteractive then
                            "pointer-events-auto"

                        else
                            "pointer-events-none"
                       )
                )
             ]
                ++ config.tintStyle
            )
            [ svg
                [ SvgAttr.viewBox geom.svgViewBox
                , SvgAttr.class ("pointer-events-none select-none absolute left-0 -top-6 overflow-visible z-0 " ++ geom.svgClass)
                , Attr.style "opacity" (String.fromFloat (clamp 0.0 1.0 (e / 0.14)))
                , Attr.attribute "aria-hidden" "true"
                , Attr.attribute "focusable" "false"
                ]
                [ path
                    [ SvgAttr.d geom.pathD
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]
            , div
                (innerIdAttr
                    ++ [ Attr.class ("relative z-10 isolate flex-1 min-h-0 flex flex-col " ++ geom.squircleClass) ]
                    ++ motionAttrs
                )
                (children
                    ++ [ if e > 0.995 then
                            config.overlayHtml

                         else
                            Html.text ""
                       ]
                )
            ]


viewProgressiveBlur : BlurEdge -> String -> List (Html.Attribute msg) -> Html msg
viewProgressiveBlur edge heightClass tintStyle =
    let
        edgeClass =
            case edge of
                TopBlur ->
                    "top-0 pblur"

                BottomBlur ->
                    "bottom-0 pblur pblur-bottom"
    in
    div
        ([ Attr.attribute "aria-hidden" "true"
         , Attr.class ("pointer-events-none select-none absolute inset-x-0 z-20 " ++ heightClass ++ " " ++ edgeClass)
         ]
            ++ tintStyle
        )
        [ Html.node "i" [] [], Html.node "i" [] [] ]

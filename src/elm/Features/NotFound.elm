module Features.NotFound exposing
    ( Model
    , Msg
    , ViewConfig
    , init
    , isAnimating
    , tick
    , update
    , view
    , viewDesktopEscapeWing
    )

import Data.Route exposing (Route(..))
import Data.Theme exposing (Theme(..))
import Effects.DitherDigits as DitherDigits
import Effects.TocWingMorph as TocWingMorph
import Html exposing (Html, a, button, code, div, h1, nav, p, section, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Svg exposing (path, rect, svg)
import Svg.Attributes as SvgAttr


type alias Model =
    { ditherDigits : DitherDigits.Model
    }


type Msg
    = DitherDigitsMsg DitherDigits.Msg


type alias ViewConfig msg =
    { toMsg : Msg -> msg
    , onNavigate : Route -> msg
    , onToggleTheme : msg
    , onToggleMotion : msg
    , theme : Theme
    , motionPlaying : Bool
    , currentYear : String
    }


init : Model
init =
    { ditherDigits = DitherDigits.init
    }


isAnimating : Model -> Bool
isAnimating model =
    DitherDigits.isAnimating model.ditherDigits


tick : Bool -> Float -> Model -> Model
tick motionPlaying dtMs model =
    { model | ditherDigits = DitherDigits.tick motionPlaying dtMs model.ditherDigits }


update : Msg -> Model -> Model
update msg model =
    case msg of
        DitherDigitsMsg subMsg ->
            { model | ditherDigits = DitherDigits.update subMsg model.ditherDigits }


focusRing : String
focusRing =
    "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[var(--page-fg)] focus-visible:ring-offset-4 focus-visible:ring-offset-[var(--page-bg)]"


onInternalLinkClick : msg -> Html.Attribute msg
onInternalLinkClick msg =
    Events.preventDefaultOn "click"
        (Decode.map4
            (\ctrl meta shift alt ->
                if ctrl || meta || shift || alt then
                    Decode.fail "modifier click"

                else
                    Decode.succeed ( msg, True )
            )
            (Decode.field "ctrlKey" Decode.bool)
            (Decode.field "metaKey" Decode.bool)
            (Decode.field "shiftKey" Decode.bool)
            (Decode.field "altKey" Decode.bool)
            |> Decode.andThen identity
        )


view : ViewConfig msg -> String -> Model -> Html msg
view config requestedPath model =
    let
        displayPath =
            if String.startsWith "/" requestedPath then
                requestedPath

            else
                "/" ++ requestedPath
    in
    div [ Attr.class "flex-1 flex flex-col justify-center pointer-events-auto py-4" ]
        [ section
            [ Attr.attribute "aria-labelledby" "not-found-heading"
            , Attr.class "flex flex-col gap-y-5 sm:grid sm:grid-cols-[2.75rem_1fr_2.75rem] sm:gap-x-6 sm:items-center"
            ]
            [ viewVerticalStatusRail "404" "NO SIGNAL" "var(--callout-warn-bg)" "var(--callout-warn-fg)"
            , div [ Attr.class "min-w-0 w-full max-w-[34rem] mx-auto space-y-6 flex flex-col items-center text-center" ]
                [ div [ Attr.class "w-full flex justify-center py-2" ]
                    [ DitherDigits.view config.theme "404" model.ditherDigits
                        |> Html.map (DitherDigitsMsg >> config.toMsg)
                    ]
                , div [ Attr.class "space-y-2.5 max-w-[28rem]" ]
                    [ h1
                        [ Attr.id "not-found-heading"
                        , Attr.class "font-display font-semibold text-2xl sm:text-[2rem] leading-[1.1] tracking-[-0.03em] text-balance text-[var(--page-fg)]"
                        ]
                        [ text "Page not found." ]
                    , p [ Attr.class "text-[14.5px] leading-[1.6] text-pretty text-[var(--page-muted)]" ]
                        [ text "Nothing lives at "
                        , code [ Attr.class "font-mono text-[12.5px] px-1.5 py-0.5 code-squircle bg-[var(--code-bg)] border border-[var(--code-border)] text-[var(--page-fg)] break-all" ]
                            [ text displayPath ]
                        , text ". Head back to the portfolio or jump to another route."
                        ]
                    ]
                , div [ Attr.class "flex flex-wrap items-center justify-center gap-3 pt-1" ]
                    [ a
                        [ Attr.href "/"
                        , onInternalLinkClick (config.onNavigate Home)
                        , Attr.class ("group inline-flex items-center gap-x-2 px-3.5 py-2 btn-squircle bg-[#8b75ff]/14 hover:bg-[#8b75ff]/24 font-mono text-xs font-medium text-[var(--callout-note-bg)] light:text-[#443299] transition-colors duration-150 " ++ focusRing)
                        ]
                        [ chevronLeftIcon
                        , span [] [ text "Return home" ]
                        ]
                    , a
                        [ Attr.href "/blog"
                        , onInternalLinkClick (config.onNavigate BlogIndex)
                        , Attr.class ("inline-flex items-center gap-x-1.5 px-3 py-2 btn-squircle bg-[var(--surface-1)] hover:bg-[var(--surface-2)] border border-[var(--code-border)] font-mono text-xs text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 " ++ focusRing)
                        ]
                        [ text "Writing" ]
                    ]
                , div [ Attr.class "w-full" ]
                    [ viewUtilityBar config ]
                ]
            , div [ Attr.class "hidden sm:block", Attr.attribute "aria-hidden" "true" ] []
            ]
        ]


viewDesktopEscapeWing : ViewConfig msg -> Float -> List (Html.Attribute msg) -> Html msg -> Html msg
viewDesktopEscapeWing config morphProgress tintStyle overlayHtml =
    let
        e =
            clamp 0.0 1.08 morphProgress

        isVisible =
            e > 0.002

        isInteractive =
            e > 0.7

        contentAlpha =
            clamp 0.0 1.0 ((e - 0.55) / 0.42)

        slidePx =
            (1.0 - contentAlpha) * 10.0

        clipStyle =
            case TocWingMorph.wingClipPath e of
                Just clipVal ->
                    [ Attr.style "clip-path" clipVal ]

                Nothing ->
                    []

        pathD =
            TocWingMorph.wingPath e
    in
    if not isVisible then
        Html.text ""

    else
        div
            ([ Attr.id "desktop-escape-wing"
             , Attr.attribute "data-grainient-shield" "true"
             , Attr.attribute "aria-label" "Quick navigation"
             , Attr.attribute "aria-hidden"
                (if isInteractive then
                    "false"

                 else
                    "true"
                )
             , Attr.class
                ("hidden xl:flex flex-col absolute right-full top-1/2 -translate-y-1/2 h-[24rem] w-[216px] z-[5] text-[var(--page-bg)] select-text "
                    ++ (if isInteractive then
                            "pointer-events-auto"

                        else
                            "pointer-events-none"
                       )
                )
             ]
                ++ tintStyle
            )
            [ svg
                [ SvgAttr.viewBox "0 0 216 432"
                , SvgAttr.class "pointer-events-none select-none absolute left-0 -top-6 w-[216px] h-[432px] overflow-visible z-0 [filter:drop-shadow(-8px_10px_20px_var(--wing-shadow-color))]"
                , Attr.style "opacity" (String.fromFloat (clamp 0.0 1.0 (e / 0.14)))
                , Attr.attribute "aria-hidden" "true"
                , Attr.attribute "focusable" "false"
                ]
                [ path
                    [ SvgAttr.d pathD
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]
            , div
                ([ Attr.class "relative z-10 flex-1 min-h-0 flex flex-col justify-between p-5 text-[var(--page-fg)]"
                 , Attr.style "opacity" (String.fromFloat contentAlpha)
                 , Attr.style "transform" ("translateX(" ++ String.fromFloat slidePx ++ "px)")
                 ]
                    ++ clipStyle
                )
                [ div [ Attr.class "space-y-4" ]
                    [ div [ Attr.class "space-y-1" ]
                        [ p [ Attr.class "font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--page-subtle)]" ]
                            [ text "Escape hatch" ]
                        , p [ Attr.class "text-xs text-[var(--page-muted)]" ]
                            [ text "Jump to an open route." ]
                        ]
                    , nav [ Attr.class "flex flex-col gap-1 font-mono text-xs" ]
                        [ viewWingLink config "/" "Portfolio" Home
                        , viewWingLink config "/blog" "Writing" BlogIndex
                        ]
                    ]
                , div [ Attr.class "pt-3 border-t border-[var(--page-line)] flex items-center justify-between font-mono text-[11px]" ]
                    [ button
                        [ Attr.type_ "button"
                        , Events.onClick config.onToggleTheme
                        , Attr.class ("text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 cursor-pointer rounded-xs " ++ focusRing)
                        ]
                        [ text
                            (case config.theme of
                                Dark ->
                                    "Light"

                                Light ->
                                    "Dark"
                            )
                        ]
                    , button
                        [ Attr.type_ "button"
                        , Events.onClick config.onToggleMotion
                        , Attr.class ("text-[var(--page-subtle)] hover:text-[var(--page-fg)] transition-colors duration-150 cursor-pointer rounded-xs " ++ focusRing)
                        ]
                        [ text
                            (if config.motionPlaying then
                                "Pause"

                             else
                                "Play"
                            )
                        ]
                    ]
                ]
            , overlayHtml
            ]


viewWingLink : ViewConfig msg -> String -> String -> Route -> Html msg
viewWingLink config hrefPath labelText target =
    a
        [ Attr.href hrefPath
        , onInternalLinkClick (config.onNavigate target)
        , Attr.class ("flex items-center justify-between py-1.5 px-2 -mx-2 rounded-sm text-[var(--page-muted)] hover:text-[var(--page-fg)] hover:bg-[var(--surface-1)] transition-colors duration-150 " ++ focusRing)
        ]
        [ span [] [ text labelText ]
        , span [ Attr.class "text-[10px] text-[var(--page-subtle)]" ] [ text hrefPath ]
        ]


viewUtilityBar : ViewConfig msg -> Html msg
viewUtilityBar config =
    div [ Attr.class "pt-4 border-t border-[var(--page-line)] flex flex-wrap items-center justify-between gap-x-4 gap-y-1 font-mono text-[11px] text-[var(--page-subtle)]" ]
        [ div [ Attr.class "flex items-center gap-x-4" ]
            [ a
                [ Attr.href "/"
                , onInternalLinkClick (config.onNavigate Home)
                , Attr.class ("inline-flex items-center min-h-11 sm:min-h-7 text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 rounded-xs " ++ focusRing)
                ]
                [ text "Portfolio" ]
            , a
                [ Attr.href "/blog"
                , onInternalLinkClick (config.onNavigate BlogIndex)
                , Attr.class ("inline-flex items-center min-h-11 sm:min-h-7 text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 rounded-xs " ++ focusRing)
                ]
                [ text "Blog" ]
            ]
        , div [ Attr.class "flex items-center gap-x-4" ]
            [ button
                [ Attr.type_ "button"
                , Events.onClick config.onToggleTheme
                , Attr.class ("inline-flex items-center min-h-11 sm:min-h-7 text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 cursor-pointer rounded-xs " ++ focusRing)
                ]
                [ text
                    (case config.theme of
                        Dark ->
                            "Light"

                        Light ->
                            "Dark"
                    )
                ]
            , button
                [ Attr.type_ "button"
                , Events.onClick config.onToggleMotion
                , Attr.class ("inline-flex items-center min-h-11 sm:min-h-7 text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 cursor-pointer rounded-xs " ++ focusRing)
                ]
                [ text
                    (if config.motionPlaying then
                        "Pause"

                     else
                        "Play"
                    )
                ]
            , span [ Attr.class "tabular-nums" ] [ text ("© " ++ config.currentYear) ]
            ]
        ]


viewVerticalStatusRail : String -> String -> String -> String -> Html msg
viewVerticalStatusRail codeLabel statusText bgColor fgColor =
    div [ Attr.class "flex flex-row sm:flex-col-reverse items-center justify-center sm:justify-start gap-2.5 sm:gap-3 shrink-0" ]
        [ div
            [ Attr.class "inline-flex sm:flex-col items-stretch h-5 sm:h-auto sm:w-7"
            , Attr.style "color" bgColor
            ]
            [ div [ Attr.class "hidden sm:block" ] [ ditherCapSvg ]
            , span
                [ Attr.class "font-mono text-[10px] font-medium tracking-[0.14em] px-2 sm:px-0 sm:py-2.5 flex items-center justify-center leading-none"
                , Attr.style "background-color" bgColor
                , Attr.style "color" fgColor
                ]
                [ span [ Attr.class "sm:vertical-heading" ] [ text codeLabel ] ]
            , div [ Attr.class "sm:hidden flex items-stretch" ] [ ditherTailSvg ]
            ]
        , span [ Attr.class "font-mono text-[10px] tracking-[0.14em] text-[var(--page-subtle)] whitespace-nowrap" ]
            [ span [ Attr.class "sm:vertical-heading" ] [ text statusText ] ]
        ]


ditherTailSvg : Html msg
ditherTailSvg =
    svg
        [ SvgAttr.viewBox "0 0 6 6"
        , SvgAttr.preserveAspectRatio "none"
        , SvgAttr.class "block w-4 h-full -ml-px shrink-0"
        , Attr.attribute "shape-rendering" "crispEdges"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ rect [ SvgAttr.x "0", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "6", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "1", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "2", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "1", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "2", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "2", SvgAttr.y "1", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "2", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "2", SvgAttr.y "5", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "4", SvgAttr.y "1", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "4", SvgAttr.y "5", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "5", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        ]


ditherCapSvg : Html msg
ditherCapSvg =
    svg
        [ SvgAttr.viewBox "0 0 12 8"
        , SvgAttr.preserveAspectRatio "none"
        , SvgAttr.class "block w-full h-3.5 -mb-px"
        , Attr.attribute "shape-rendering" "crispEdges"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ rect [ SvgAttr.x "1", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "5", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "9", SvgAttr.y "0", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "1", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "7", SvgAttr.y "1", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "11", SvgAttr.y "1", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "0", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "2", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "4", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "6", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "8", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "10", SvgAttr.y "2", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "1", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "5", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "7", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "9", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "11", SvgAttr.y "3", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "0", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "2", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "4", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "6", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "8", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "10", SvgAttr.y "4", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "0", SvgAttr.y "5", SvgAttr.width "2", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "3", SvgAttr.y "5", SvgAttr.width "3", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "7", SvgAttr.y "5", SvgAttr.width "3", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "11", SvgAttr.y "5", SvgAttr.width "1", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "0", SvgAttr.y "6", SvgAttr.width "4", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "5", SvgAttr.y "6", SvgAttr.width "4", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "10", SvgAttr.y "6", SvgAttr.width "2", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        , rect [ SvgAttr.x "0", SvgAttr.y "7", SvgAttr.width "12", SvgAttr.height "1", SvgAttr.fill "currentColor" ] []
        ]


chevronLeftIcon : Html msg
chevronLeftIcon =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.stroke "currentColor"
        , SvgAttr.strokeWidth "1.75"
        , SvgAttr.strokeLinecap "round"
        , SvgAttr.strokeLinejoin "round"
        , SvgAttr.class "w-3.5 h-3.5 transition-transform duration-150 group-hover:-translate-x-0.5"
        , Attr.attribute "aria-hidden" "true"
        ]
        [ path [ SvgAttr.d "M10 3.5L5.5 8L10 12.5" ] [] ]

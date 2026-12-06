module UI.Controls exposing (Config, viewBar, viewHomeBar)

import Data.Theme exposing (Theme(..))
import Html exposing (Html, a, button, div, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Svg exposing (circle, g, path, svg)
import Svg.Attributes as SvgAttr


type alias Config msg =
    { theme : Theme
    , motionPlaying : Bool
    , onToggleTheme : msg
    , onToggleMotion : msg
    }


focusRing : String
focusRing =
    "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[var(--page-fg)] focus-visible:ring-offset-2 focus-visible:ring-offset-[var(--page-bg)]"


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


viewBar : Config msg -> Html msg
viewBar config =
    viewGroup
        [ viewThemeButton config
        , viewMotionButton config
        ]


viewHomeBar : Config msg -> { blogHref : String, onOpenBlog : msg } -> Html msg
viewHomeBar config blogConfig =
    viewGroup
        [ viewThemeButton config
        , viewMotionButton config
        , viewBlogButton blogConfig
        ]


viewGroup : List (Html msg) -> Html msg
viewGroup children =
    div
        [ Attr.attribute "role" "group"
        , Attr.attribute "aria-label" "Site controls"
        , Attr.attribute "data-controls-bar" "true"
        , Attr.class "relative inline-flex items-center gap-0.5 h-7 p-1 btn-squircle bg-[var(--surface-2)]"
        ]
        (div
            [ Attr.attribute "data-controls-pill" "true"
            , Attr.attribute "aria-hidden" "true"
            , Attr.class "controls-slide-pill pointer-events-none absolute left-0 top-1 bottom-1 z-0 pill-squircle bg-[var(--tab-bg)]"
            ]
            []
            :: children
        )


viewThemeButton : Config msg -> Html msg
viewThemeButton config =
    let
        ( labelText, themeAttr ) =
            case config.theme of
                Dark ->
                    ( "Switch to light theme", "dark" )

                Light ->
                    ( "Switch to dark theme", "light" )
    in
    button
        [ Attr.type_ "button"
        , Attr.attribute "data-controls-item" "true"
        , Events.onClick config.onToggleTheme
        , Attr.attribute "aria-label" labelText
        , Attr.title labelText
        , Attr.class
            ("relative z-10 inline-flex items-center justify-center h-full px-1.5 pill-squircle text-[var(--page-subtle)] hover:text-[var(--page-fg)] transition-colors duration-150 cursor-pointer "
                ++ focusRing
            )
        ]
        [ viewThemeMorphIcon themeAttr ]


viewMotionButton : Config msg -> Html msg
viewMotionButton config =
    let
        ( ariaLabel, titleText, playingAttr ) =
            if config.motionPlaying then
                ( "Pause background motion", "Pause motion", "true" )

            else
                ( "Resume background motion", "Resume motion", "false" )

        stateClass =
            if config.motionPlaying then
                "text-[var(--page-subtle)] hover:text-[var(--page-fg)]"

            else
                "bg-[var(--tab-bg)]/55 text-[var(--page-fg)]"
    in
    button
        [ Attr.type_ "button"
        , Attr.attribute "data-controls-item" "true"
        , Events.onClick config.onToggleMotion
        , Attr.attribute "aria-pressed"
            (if config.motionPlaying then
                "false"

             else
                "true"
            )
        , Attr.attribute "aria-label" ariaLabel
        , Attr.title titleText
        , Attr.class
            ("relative z-10 inline-flex items-center justify-center h-full px-1.5 pill-squircle transition-colors duration-150 cursor-pointer "
                ++ stateClass
                ++ " "
                ++ focusRing
            )
        ]
        [ viewMotionMorphIcon playingAttr ]


viewBlogButton : { blogHref : String, onOpenBlog : msg } -> Html msg
viewBlogButton { blogHref, onOpenBlog } =
    a
        [ Attr.href blogHref
        , Attr.attribute "data-controls-item" "true"
        , onInternalLinkClick onOpenBlog
        , Attr.attribute "translate" "no"
        , Attr.class
            ("morph-blog-btn relative z-10 inline-flex items-center gap-1 h-full px-2 pill-squircle font-mono text-[11px] font-medium leading-none text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 "
                ++ focusRing
            )
        ]
        [ span [] [ text "Blog" ]
        , svg
            [ SvgAttr.viewBox "0 0 16 16"
            , SvgAttr.fill "none"
            , SvgAttr.class "morph-blog-arrow size-3 shrink-0 overflow-visible"
            , Attr.attribute "aria-hidden" "true"
            , Attr.attribute "focusable" "false"
            ]
            [ path
                [ SvgAttr.d "M3.25 8H11.5"
                , Attr.attribute "pathLength" "10"
                , SvgAttr.stroke "currentColor"
                , SvgAttr.strokeWidth "1.5"
                , SvgAttr.strokeLinecap "round"
                , SvgAttr.strokeLinejoin "round"
                , SvgAttr.class "morph-blog-shaft"
                ]
                []
            , path
                [ SvgAttr.d "M6.5 4.25L10.25 8L6.5 11.75"
                , SvgAttr.stroke "currentColor"
                , SvgAttr.strokeWidth "1.5"
                , SvgAttr.strokeLinecap "round"
                , SvgAttr.strokeLinejoin "round"
                , SvgAttr.class "morph-blog-head"
                ]
                []
            ]
        ]


viewThemeMorphIcon : String -> Html msg
viewThemeMorphIcon themeAttr =
    let
        rayPaths =
            [ "M8 3V1.5"
            , "M11.54 4.46L12.6 3.4"
            , "M13 8H14.5"
            , "M11.54 11.54L12.6 12.6"
            , "M8 13V14.5"
            , "M4.46 11.54L3.4 12.6"
            , "M3 8H1.5"
            , "M4.46 4.46L3.4 3.4"
            ]

        renderRay idx dStr =
            path
                [ SvgAttr.d dStr
                , Attr.attribute "pathLength" "10"
                , SvgAttr.stroke "currentColor"
                , SvgAttr.strokeWidth "1.5"
                , SvgAttr.strokeLinecap "round"
                , SvgAttr.strokeLinejoin "round"
                , SvgAttr.class "morph-sun-ray"
                , Attr.style "--ray-i" (String.fromInt idx)
                ]
                []
    in
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "morph-theme-icon size-3.5 shrink-0 overflow-visible"
        , Attr.attribute "data-theme" themeAttr
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ circle
            [ SvgAttr.cx "8"
            , SvgAttr.cy "8"
            , SvgAttr.r "2.75"
            , Attr.attribute "pathLength" "20"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-sun-core"
            ]
            []
        , g [ SvgAttr.class "morph-sun-rays" ]
            (List.indexedMap renderRay rayPaths)
        , path
            [ SvgAttr.d "M13.25 9.65A5.25 5.25 0 0 1 6.35 2.75a5.25 5.25 0 1 0 6.9 6.9Z"
            , Attr.attribute "pathLength" "40"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-moon"
            ]
            []
        ]


viewMotionMorphIcon : String -> Html msg
viewMotionMorphIcon playingAttr =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "morph-motion-icon size-3.5 shrink-0 overflow-visible"
        , Attr.attribute "data-playing" playingAttr
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ path
            [ SvgAttr.d "M5.25 3.25V12.75"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-spine"
            ]
            []
        , path
            [ SvgAttr.d "M10.75 3.25V12.75"
            , Attr.attribute "pathLength" "10"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-pause-right"
            ]
            []
        , path
            [ SvgAttr.d "M4.5 3.25L12.5 8L4.5 12.75"
            , Attr.attribute "pathLength" "20"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-play-chevron"
            ]
            []
        ]

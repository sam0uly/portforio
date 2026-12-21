module Features.HomeContact exposing (Config, CopyState(..), CopyTarget(..), HoverPill, view)

import Features.Blog as Blog
import Html exposing (Html, a, button, div, p, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Svg exposing (circle, path, rect, svg)
import Svg.Attributes as SvgAttr


type CopyState
    = CopyIdle
    | CopySucceeded
    | CopyFailed


type CopyTarget
    = CopyTargetEmail
    | CopyTargetDiscord


type alias HoverPill =
    { id : String
    , accent : String
    , left : Float
    , top : Float
    , width : Float
    , height : Float
    , visible : Bool
    , animate : Bool
    }


type alias Config msg =
    { copyState : CopyState
    , copyTarget : Maybe CopyTarget
    , hoveredPill : Maybe HoverPill
    , onCopyEmail : msg
    , onCopyDiscord : msg
    , onHoverCard : Maybe HoverPill -> msg
    }


type alias ExternalCard =
    { id : String
    , name : String
    , handle : String
    , note : String
    , href : String
    , spanClass : String
    , accent : String
    , accentKey : String
    }


emailAddress : String
emailAddress =
    "alasamouly@gmail.com"


discordUsername : String
discordUsername =
    "o6.r"


focusRing : String
focusRing =
    "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[var(--page-fg)] focus-visible:ring-offset-4 focus-visible:ring-offset-[var(--page-bg)]"


view : Config msg -> Html msg
view config =
    div [ Attr.class "min-w-0 pt-0.5 space-y-3.5" ]
        [ p [ Attr.class "text-[14px] leading-relaxed text-pretty text-[var(--page-muted)]" ]
            [ text "I live on "
            , span [ Attr.attribute "translate" "no", Attr.class "text-[var(--page-fg)] font-medium" ] [ text "Discord" ]
            , text ". Email is for work and anything important."
            ]
        , viewEmailBar config
        , viewContactGrid config
        ]


viewEmailBar : Config msg -> Html msg
viewEmailBar config =
    let
        emailCopyState =
            if config.copyTarget == Just CopyTargetEmail then
                config.copyState

            else
                CopyIdle

        isCopied =
            emailCopyState == CopySucceeded

        railClass =
            if isCopied then
                "pointer-events-none absolute inset-x-0 bottom-0 h-full og-grainient opacity-100 transition-[height,opacity] duration-250 ease-out"

            else
                "pointer-events-none absolute inset-x-0 bottom-0 h-[2px] group-hover:h-full og-grainient opacity-75 group-hover:opacity-100 transition-[height,opacity] duration-250 ease-out"

        textClass =
            if isCopied then
                "text-white light:text-[#0c0a14]"

            else
                "text-[var(--page-fg)] hover:text-white light:hover:text-[#0c0a14]"

        labelText =
            case emailCopyState of
                CopySucceeded ->
                    "Done"

                CopyFailed ->
                    "Unavailable"

                CopyIdle ->
                    "Copy"
    in
    div
        [ Attr.class "relative overflow-hidden box-squircle contact-email-bar bg-[var(--surface-2)] px-3.5 py-2.5 flex items-center justify-between gap-3"
        , Attr.attribute "data-copied"
            (if isCopied then
                "true"

             else
                "false"
            )
        ]
        [ div [ Attr.class "min-w-0 flex items-center gap-2.5" ]
            [ mailIcon
            , a
                [ Attr.href ("mailto:" ++ emailAddress)
                , Attr.attribute "translate" "no"
                , Attr.class
                    ("font-mono text-[13px] font-medium text-[var(--page-fg)] underline decoration-current/30 underline-offset-4 transition-[color,text-decoration-color] duration-150 hover:decoration-current break-all rounded-xs "
                        ++ focusRing
                    )
                ]
                [ text emailAddress ]
            ]
        , button
            [ Attr.type_ "button"
            , Events.onClick config.onCopyEmail
            , Attr.attribute "aria-label"
                (if isCopied then
                    "Copied email address"

                 else
                    "Copy email address"
                )
            , Attr.class
                ("group relative overflow-hidden shrink-0 btn-squircle bg-[var(--surface-3)] px-2.5 py-1.5 inline-flex items-center gap-1.5 font-mono text-[11px] font-medium transition-colors duration-200 cursor-pointer "
                    ++ textClass
                    ++ " "
                    ++ focusRing
                )
            ]
            [ span [ Attr.class railClass, Attr.attribute "aria-hidden" "true" ] []
            , span [ Attr.class "relative z-10 inline-flex items-center gap-1.5 leading-none" ]
                [ Blog.viewCopyIcon isCopied
                , span [ Attr.class "inline-block" ]
                    [ text labelText ]
                ]
            ]
        ]


pillRectDecoder : String -> String -> (Maybe HoverPill -> msg) -> Decode.Decoder msg
pillRectDecoder id accentKey toMsg =
    Decode.field "currentTarget"
        (Decode.map4
            (\l t w h ->
                toMsg
                    (Just
                        { id = id
                        , accent = accentKey
                        , left = l
                        , top = t
                        , width = w
                        , height = h
                        , visible = True
                        , animate = False
                        }
                    )
            )
            (Decode.field "offsetLeft" Decode.float)
            (Decode.field "offsetTop" Decode.float)
            (Decode.field "offsetWidth" Decode.float)
            (Decode.field "offsetHeight" Decode.float)
        )


visibleHoverId : Maybe HoverPill -> Maybe String
visibleHoverId maybePill =
    maybePill
        |> Maybe.andThen
            (\p ->
                if p.visible then
                    Just p.id

                else
                    Nothing
            )


viewContactGrid : Config msg -> Html msg
viewContactGrid config =
    let
        pillLeft =
            config.hoveredPill
                |> Maybe.map .left
                |> Maybe.withDefault 0

        pillTop =
            config.hoveredPill
                |> Maybe.map .top
                |> Maybe.withDefault 0

        pillWidth =
            config.hoveredPill
                |> Maybe.map .width
                |> Maybe.withDefault 0

        pillHeight =
            config.hoveredPill
                |> Maybe.map .height
                |> Maybe.withDefault 0

        isPillVisible =
            Maybe.map .visible config.hoveredPill == Just True

        pillClass =
            (if Maybe.map .animate config.hoveredPill == Just True then
                "contact-slide-pill"

             else
                "contact-slide-pill-snap"
            )
                ++ " pointer-events-none absolute left-0 top-0 z-10 box-squircle"
    in
    div
        [ Attr.attribute "data-contact-grid" "true"
        , Events.onMouseLeave (config.onHoverCard Nothing)
        , Attr.class "relative grid grid-cols-1 sm:grid-cols-6 gap-2"
        ]
        [ div
            [ Attr.id "contact-slide-pill"
            , Attr.attribute "aria-hidden" "true"
            , Attr.class pillClass
            , Attr.attribute "data-accent" (config.hoveredPill |> Maybe.map .accent |> Maybe.withDefault "tab")
            , Attr.style "transform" ("translate3d(" ++ String.fromFloat pillLeft ++ "px, " ++ String.fromFloat pillTop ++ "px, 0)")
            , Attr.style "width" (String.fromFloat pillWidth ++ "px")
            , Attr.style "height" (String.fromFloat pillHeight ++ "px")
            , Attr.style "opacity"
                (if isPillVisible then
                    "1"

                 else
                    "0"
                )
            ]
            []
        , viewExternalCard config
            { id = "github"
            , name = "GitHub"
            , handle = "@sam0uly"
            , note = "Go, TUIs & open source"
            , href = "https://github.com/sam0uly"
            , spanClass = "sm:col-span-2"
            , accent = "var(--callout-note-bg)"
            , accentKey = "note"
            }
        , viewExternalCard config
            { id = "x"
            , name = "X"
            , handle = "@sam0uly"
            , note = "Builds & quick updates"
            , href = "https://x.com/sam0uly"
            , spanClass = "sm:col-span-2"
            , accent = "var(--tab-bg)"
            , accentKey = "tab"
            }
        , viewDiscordCard config
        , viewExternalCard config
            { id = "whatsapp"
            , name = "WhatsApp"
            , handle = "01112007898"
            , note = "Direct chat"
            , href = "https://wa.me/201112007898"
            , spanClass = "sm:col-span-3"
            , accent = "var(--callout-tip-bg)"
            , accentKey = "tip"
            }
        , viewExternalCard config
            { id = "charm"
            , name = "Charm"
            , handle = "charm.land"
            , note = "Where I build terminal tools"
            , href = "https://charm.land"
            , spanClass = "sm:col-span-3"
            , accent = "#ff4fbf"
            , accentKey = "charm"
            }
        ]


viewExternalCard : Config msg -> ExternalCard -> Html msg
viewExternalCard config card =
    let
        hoveredId =
            visibleHoverId config.hoveredPill

        isHovered =
            hoveredId == Just card.id

        isDimmed =
            hoveredId /= Nothing && not isHovered
    in
    a
        (Attr.href card.href
            :: Attr.target "_blank"
            :: Attr.rel "noopener noreferrer"
            :: cardContainerAttrs
                { id = card.id
                , spanClass = card.spanClass ++ " morph-link-btn"
                , accentKey = card.accentKey
                , isCopied = False
                , copiedBg = Nothing
                , onHoverCard = config.onHoverCard
                }
        )
        (cardContents
            { id = card.id
            , name = card.name
            , handle = card.handle
            , note = card.note
            , accent = card.accent
            , rightIndicator = externalArrowIcon
            , isActive = isHovered
            , isDimmed = isDimmed
            }
        )


viewDiscordCard : Config msg -> Html msg
viewDiscordCard config =
    let
        discordCopyState =
            if config.copyTarget == Just CopyTargetDiscord then
                config.copyState

            else
                CopyIdle

        isDiscordCopied =
            discordCopyState == CopySucceeded

        hoveredId =
            visibleHoverId config.hoveredPill

        isHovered =
            hoveredId == Just "discord"

        isDimmed =
            hoveredId /= Nothing && not isHovered && not isDiscordCopied

        noteText =
            case discordCopyState of
                CopySucceeded ->
                    "Copied to clipboard"

                CopyFailed ->
                    "Clipboard unavailable"

                CopyIdle ->
                    "Click to copy username"
    in
    button
        (Attr.type_ "button"
            :: Events.onClick config.onCopyDiscord
            :: Attr.attribute "aria-label"
                (if isDiscordCopied then
                    "Copied Discord username o6.r"

                 else
                    "Copy Discord username o6.r"
                )
            :: cardContainerAttrs
                { id = "discord"
                , spanClass = "sm:col-span-2 text-left cursor-pointer"
                , accentKey = "discord"
                , isCopied = isDiscordCopied
                , copiedBg = Just "color-mix(in srgb, #5865f2 16%, var(--surface-2))"
                , onHoverCard = config.onHoverCard
                }
        )
        (cardContents
            { id = "discord"
            , name = "Discord"
            , handle = discordUsername
            , note = noteText
            , accent = "#5865f2"
            , rightIndicator = Blog.viewCopyIcon isDiscordCopied
            , isActive = isHovered || isDiscordCopied
            , isDimmed = isDimmed
            }
        )


cardContainerAttrs :
    { id : String
    , spanClass : String
    , accentKey : String
    , isCopied : Bool
    , copiedBg : Maybe String
    , onHoverCard : Maybe HoverPill -> msg
    }
    -> List (Html.Attribute msg)
cardContainerAttrs opts =
    let
        bgAttrs =
            case ( opts.isCopied, opts.copiedBg ) of
                ( True, Just bg ) ->
                    [ Attr.style "background-color" bg ]

                _ ->
                    []

        bgClass =
            if opts.isCopied && opts.copiedBg /= Nothing then
                ""

            else
                " bg-[var(--surface-1)]/75"
    in
    [ Attr.attribute "data-contact-item" opts.id
    , Attr.attribute "data-pill-accent" opts.accentKey
    , Attr.attribute "translate" "no"
    , Events.on "mouseenter" (pillRectDecoder opts.id opts.accentKey opts.onHoverCard)
    , Events.on "focus" (pillRectDecoder opts.id opts.accentKey opts.onHoverCard)
    , Events.on "blur" (Decode.succeed (opts.onHoverCard Nothing))
    , Attr.class
        ("group relative overflow-hidden box-squircle px-3.5 py-2.5 flex flex-col gap-0.5 transition-[background-color] duration-200 "
            ++ opts.spanClass
            ++ bgClass
            ++ " "
            ++ focusRing
        )
    ]
        ++ bgAttrs


cardContents :
    { id : String
    , name : String
    , handle : String
    , note : String
    , accent : String
    , rightIndicator : Html msg
    , isActive : Bool
    , isDimmed : Bool
    }
    -> List (Html msg)
cardContents card =
    [ div
        [ Attr.class "relative z-20 w-full flex flex-col gap-0.5 transition-opacity duration-200"
        , Attr.style "opacity"
            (if card.isDimmed then
                "0.48"

             else
                "1"
            )
        ]
        [ div [ Attr.class "w-full flex items-center justify-between gap-2 text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150" ]
            [ div [ Attr.class "inline-flex items-center gap-1.5 min-w-0" ]
                [ platformIcon card.id
                , span [ Attr.class "text-[13.5px] font-medium text-[var(--page-fg)] truncate" ]
                    [ text card.name ]
                ]
            , card.rightIndicator
            ]
        , span [ Attr.class "font-mono text-[11px] text-[var(--page-subtle)] tabular-nums" ]
            [ text card.handle ]
        , span [ Attr.class "text-[12px] text-[var(--page-muted)] mt-0.5 pr-4" ]
            [ text card.note ]
        ]
    , bayerCornerPip card.accent card.isActive
    ]


mailIcon : Html msg
mailIcon =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "contact-icon-mail size-[15px] shrink-0 text-[var(--page-subtle)] transition-[color,transform] duration-200"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ rect
            [ SvgAttr.x "1.75"
            , SvgAttr.y "3.25"
            , SvgAttr.width "12.5"
            , SvgAttr.height "9.5"
            , SvgAttr.rx "1.75"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.35"
            ]
            []
        , path
            [ SvgAttr.d "M2.25 4.5L8 8.75L13.75 4.5"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.35"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            ]
            []
        ]


externalArrowIcon : Html msg
externalArrowIcon =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "morph-link-arrow size-3 shrink-0 overflow-visible -rotate-45 text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150"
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
            , SvgAttr.class "morph-link-shaft"
            ]
            []
        , path
            [ SvgAttr.d "M6.5 4.25L10.25 8L6.5 11.75"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            , SvgAttr.class "morph-link-head"
            ]
            []
        ]


platformIcon : String -> Html msg
platformIcon id =
    let
        svgShell extraClass children =
            let
                extra =
                    if String.isEmpty extraClass then
                        ""

                    else
                        " " ++ extraClass
            in
            svg
                [ SvgAttr.viewBox "0 0 14 14"
                , SvgAttr.fill "none"
                , SvgAttr.class ("size-3.5 shrink-0 text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150" ++ extra)
                , Attr.attribute "aria-hidden" "true"
                , Attr.attribute "focusable" "false"
                ]
                children
    in
    case id of
        "github" ->
            svgShell "contact-icon-github"
                [ path
                    [ SvgAttr.d "M7 1.25a5.75 5.75 0 0 0-1.82 11.2c.29.05.39-.12.39-.28v-1.08c-1.59.34-1.93-.67-1.93-.67-.26-.66-.64-.84-.64-.84-.52-.35.04-.34.04-.34.58.04.88.59.88.59.51.88 1.35.62 1.68.48.05-.37.2-.62.37-.77-1.27-.14-2.6-.63-2.6-2.82 0-.62.22-1.13.59-1.53-.06-.15-.26-.73.06-1.51 0 0 .48-.15 1.58.59a5.48 5.48 0 0 1 2.88 0c1.1-.74 1.58-.59 1.58-.59.32.78.12 1.36.06 1.51.37.4.59.91.59 1.53 0 2.2-1.34 2.68-2.61 2.82.21.18.39.53.39 1.07v1.58c0 .16.1.33.4.28A5.75 5.75 0 0 0 7 1.25Z"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]

        "x" ->
            svgShell "contact-icon-x"
                [ path
                    [ SvgAttr.d "M10.75 2H12.5L8.68 6.37L13.18 12.25H9.66L6.9 8.64L3.74 12.25H2L6.09 7.57L1.78 2H5.39L7.88 5.3L10.75 2ZM10.14 11.21H11.1L4.87 2.98H3.83L10.14 11.21Z"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]

        "discord" ->
            svgShell ""
                [ path
                    [ SvgAttr.d "M11.35 3.1a9.5 9.5 0 0 0-2.36-.73l-.3.61a8.7 8.7 0 0 0-3.38 0l-.3-.61a9.5 9.5 0 0 0-2.36.73C1.16 5.33.76 7.5 1 9.65a9.6 9.6 0 0 0 2.9 1.46l.62-.85a6.2 6.2 0 0 1-.97-.47l.24-.18a6.8 6.8 0 0 0 6.42 0l.24.18c-.31.19-.64.35-.97.47l.62.85A9.6 9.6 0 0 0 13 9.65c.28-2.49-.47-4.64-1.65-6.55Z"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                , circle
                    [ SvgAttr.cx "5.15"
                    , SvgAttr.cy "7.18"
                    , SvgAttr.r "1.05"
                    , SvgAttr.fill "var(--surface-1)"
                    , SvgAttr.class "contact-icon-discord-eye"
                    ]
                    []
                , circle
                    [ SvgAttr.cx "8.85"
                    , SvgAttr.cy "7.18"
                    , SvgAttr.r "1.05"
                    , SvgAttr.fill "var(--surface-1)"
                    , SvgAttr.class "contact-icon-discord-eye"
                    ]
                    []
                ]

        "whatsapp" ->
            svgShell "contact-icon-whatsapp"
                [ path
                    [ SvgAttr.d "M7 1.75A5.25 5.25 0 0 0 2.47 9.66L1.75 12.25l2.65-.7A5.25 5.25 0 1 0 7 1.75Z"
                    , SvgAttr.stroke "currentColor"
                    , SvgAttr.strokeWidth "1.25"
                    , SvgAttr.strokeLinejoin "round"
                    ]
                    []
                , path
                    [ SvgAttr.d "M5.35 5.05c.14-.3.3-.31.44-.31h.38c.12 0 .28.05.42.38l.43 1.03c.08.18.04.31-.06.44l-.28.34c-.1.12-.2.24-.08.45.41.72.97 1.28 1.69 1.69.21.12.33.02.45-.08l.34-.28c.13-.1.26-.14.44-.06l1.03.43c.33.14.38.3.38.42v.38c0 .14-.01.3-.31.44-.4.19-1.26.27-2.4-.23-1.2-.53-2.36-1.69-2.89-2.89-.5-1.14-.42-2-.23-2.4Z"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]

        _ ->
            svgShell "contact-icon-charm"
                [ path
                    [ SvgAttr.d "M7 1.5L8.45 5.55L12.5 7L8.45 8.45L7 12.5L5.55 8.45L1.5 7L5.55 5.55Z"
                    , SvgAttr.stroke "currentColor"
                    , SvgAttr.strokeWidth "1.25"
                    , SvgAttr.strokeLinejoin "round"
                    ]
                    []
                , circle
                    [ SvgAttr.cx "11.25"
                    , SvgAttr.cy "2.75"
                    , SvgAttr.r "0.85"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
                ]


bayerCornerPip : String -> Bool -> Html msg
bayerCornerPip accent isActive =
    let
        pixel x y =
            rect
                [ SvgAttr.x (String.fromInt x)
                , SvgAttr.y (String.fromInt y)
                , SvgAttr.width "1"
                , SvgAttr.height "1"
                , SvgAttr.fill "currentColor"
                ]
                []
    in
    svg
        [ SvgAttr.viewBox "0 0 4 4"
        , Attr.attribute "shape-rendering" "crispEdges"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        , Attr.style "color" accent
        , SvgAttr.class
            ("pointer-events-none absolute right-2 bottom-2 z-20 size-3 transition-opacity duration-200 "
                ++ (if isActive then
                        "opacity-100"

                    else
                        "opacity-0"
                   )
            )
        ]
        [ pixel 3 0
        , pixel 2 1
        , pixel 1 2
        , pixel 3 2
        , pixel 0 3
        , pixel 2 3
        , pixel 3 3
        ]

module Features.WorkSection exposing (HoverRect, view)

import Data.Route as Route exposing (Route)
import Html exposing (Html, a, button, div, li, p, span, text, ul)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Svg exposing (path, rect, svg)
import Svg.Attributes as SvgAttr


type alias HoverRect =
    { id : String
    , top : Float
    , height : Float
    , visible : Bool
    , animate : Bool
    }


type Accent
    = AccentNote
    | AccentTip
    | AccentWarn
    | AccentCoral
    | AccentPink
    | AccentSky
    | AccentBlue
    | AccentLime


type alias WorkProject =
    { id : String
    , name : String
    , repo : String
    , summary : String
    , story : String
    , highlights : List String
    , tag : String
    , stack : List String
    , accent : Accent
    , url : String
    , pageLink : Maybe { label : String, route : Route }
    }


projects : List WorkProject
projects =
    [ { id = "twig"
      , name = "Twig"
      , repo = "sam0uly/twig"
      , summary = "Live diff viewer for working trees bigger than your screen"
      , story = "Built for reviewing large Git working trees without leaving the terminal or choking on multi-thousand-line diffs."
      , highlights =
            [ "Streams and virtualizes hunks so huge diffs stay instant"
            , "Keyboard-first navigation across files, hunks, and staged changes"
            , "Live working-tree refresh as files change on disk"
            ]
      , tag = "Building"
      , stack = [ "Go", "Bubble Tea", "Git" ]
      , accent = AccentNote
      , url = "https://github.com/sam0uly/twig"
      , pageLink = Just { label = "Project & Docs", route = Route.TwigLanding }
      }
    , { id = "mural"
      , name = "mural"
      , repo = "sam0uly/mural"
      , summary = "Terminal wallpaper manager with a pure Go Wayland daemon"
      , story = "Replaces heavy shell-scripted wallpaper setups with a single Go binary that speaks Wayland layer-shell directly."
      , highlights =
            [ "Built-in pure Go Wayland daemon with zero external compositor wrappers"
            , "Interactive TUI browser for multi-monitor wallpaper management"
            , "Smooth transitions and per-output wallpaper state persistence"
            ]
      , tag = "Go · TUI"
      , stack = [ "Go", "Wayland", "Bubble Tea" ]
      , accent = AccentTip
      , url = "https://github.com/sam0uly/mural"
      , pageLink = Nothing
      }
    , { id = "spin"
      , name = "Spin"
      , repo = "sam0uly/spin"
      , summary = "Language-agnostic project template CLI"
      , story = "Scaffolds new repositories from reusable remote or local templates without locking you into one language ecosystem."
      , highlights =
            [ "Works across Go, Rust, TypeScript, Nix, or any custom starter repo"
            , "Interactive prompts and variable substitution during generation"
            , "Companion spin-templates organization for ready-to-use starters"
            ]
      , tag = "Go"
      , stack = [ "Go", "CLI", "Templates" ]
      , accent = AccentWarn
      , url = "https://spincli.pages.dev"
      , pageLink = Nothing
      }
    , { id = "bubblemonitor"
      , name = "bubbleMonitor"
      , repo = "sam0uly/bubbleMonitor"
      , summary = "Terminal system monitor built with Bubble\u{00A0}Tea"
      , story = "A clean, responsive resource monitor crafted with Charm's TUI stack for real-time CPU, memory, and process inspection."
      , highlights =
            [ "Live CPU, memory, disk, and network telemetry at low overhead"
            , "Sortable process table with quick filtering and inspection"
            , "Adaptive Lip Gloss layout that scales cleanly across terminal sizes"
            ]
      , tag = "TUI"
      , stack = [ "Go", "Bubble Tea", "Lip Gloss" ]
      , accent = AccentCoral
      , url = "https://github.com/sam0uly/bubbleMonitor"
      , pageLink = Nothing
      }
    , { id = "mditor"
      , name = "Mditor"
      , repo = "sam0uly/mditor"
      , summary = "Terminal markdown editor on Charm libraries"
      , story = "Distraction-free markdown writing and live terminal rendering built directly on Bubble Tea and Glamour."
      , highlights =
            [ "Instant split editing with styled Glamour markdown preview"
            , "Keyboard-driven workflow designed for notes and documentation"
            , "Lightweight single binary with zero Electron or browser overhead"
            ]
      , tag = "Charm"
      , stack = [ "Go", "Glamour", "Bubble Tea" ]
      , accent = AccentPink
      , url = "https://github.com/sam0uly/mditor"
      , pageLink = Nothing
      }
    , { id = "hyprluna"
      , name = "HyprLuna"
      , repo = "sam0uly/HyprLuna"
      , summary = "Arch\u{00A0}Linux desktop shell for Hyprland and Ags"
      , story = "A full Wayland desktop environment layer for Hyprland with dynamic wallpaper theming, bar, dock, and control center."
      , highlights =
            [ "Cohesive AGS shell with workspaces, notifications, and quick settings"
            , "Automatic palette generation synced to the active wallpaper"
            , "Maintained under Lunaris-Project with community contributors"
            ]
      , tag = "Hyprland"
      , stack = [ "Hyprland", "AGS", "Linux" ]
      , accent = AccentSky
      , url = "https://github.com/sam0uly/HyprLuna"
      , pageLink = Nothing
      }
    , { id = "samouly-flake"
      , name = "Samouly\u{00A0}Flake"
      , repo = "sam0uly/samouly-flake"
      , summary = "Declarative NixOS setup for Hyprland and Niri"
      , story = "My reproducible Linux workstation defined as a single Nix flake, covering system packages, compositors, shells, and dotfiles."
      , highlights =
            [ "Supports both Hyprland and Niri Wayland compositors declaratively"
            , "Unified Home Manager modules for terminal, editors, and dev toolchains"
            , "Atomic rollbacks and identical environments across reinstalls"
            ]
      , tag = "NixOS"
      , stack = [ "Nix", "NixOS", "Niri" ]
      , accent = AccentBlue
      , url = "https://github.com/sam0uly/samouly-flake"
      , pageLink = Nothing
      }
    , { id = "samoulyvim"
      , name = "SamoulyVim"
      , repo = "sam0uly/SamoulyVim"
      , summary = "Personal Neovim configuration written in Lua"
      , story = "A fast, modular Lua Neovim setup tailored for Go, Elm, TypeScript, and Nix development with minimal startup latency."
      , highlights =
            [ "Lazy-loaded plugin architecture tuned for sub-30ms cold starts"
            , "Preconfigured LSP, formatting, and Treesitter across Go, Elm, TS, and Nix"
            , "Consistent keymaps optimized for split diffs and fast symbol navigation"
            ]
      , tag = "Neovim"
      , stack = [ "Lua", "Neovim", "LSP" ]
      , accent = AccentLime
      , url = "https://github.com/sam0uly/SamoulyVim"
      , pageLink = Nothing
      }
    ]


accentVars : Accent -> ( String, String )
accentVars accent =
    case accent of
        AccentNote ->
            ( "var(--callout-note-bg)", "var(--callout-note-fg)" )

        AccentTip ->
            ( "var(--callout-tip-bg)", "var(--callout-tip-fg)" )

        AccentWarn ->
            ( "var(--callout-warn-bg)", "var(--callout-warn-fg)" )

        AccentCoral ->
            ( "var(--tag-coral-bg)", "var(--tag-coral-fg)" )

        AccentPink ->
            ( "var(--tag-pink-bg)", "var(--tag-pink-fg)" )

        AccentSky ->
            ( "var(--tag-sky-bg)", "var(--tag-sky-fg)" )

        AccentBlue ->
            ( "var(--tag-blue-bg)", "var(--tag-blue-fg)" )

        AccentLime ->
            ( "var(--tag-lime-bg)", "var(--tag-lime-fg)" )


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


isInteractiveTarget : Decode.Decoder Bool
isInteractiveTarget =
    Decode.field "tagName" Decode.string
        |> Decode.andThen
            (\tag ->
                let
                    upper =
                        String.toUpper tag
                in
                if upper == "A" || upper == "BUTTON" then
                    Decode.succeed True

                else
                    Decode.field "parentElement" (Decode.nullable (Decode.lazy (\_ -> isInteractiveTarget)))
                        |> Decode.map (Maybe.withDefault False)
            )


hoverRectDecoder : String -> (Maybe HoverRect -> msg) -> Decode.Decoder msg
hoverRectDecoder id toMsg =
    Decode.field "currentTarget"
        (Decode.map2
            (\t h ->
                toMsg
                    (Just
                        { id = id
                        , top = t
                        , height = h
                        , visible = True
                        , animate = False
                        }
                    )
            )
            (Decode.field "offsetTop" Decode.float)
            (Decode.field "offsetHeight" Decode.float)
        )


view :
    { onToggle : String -> msg
    , onHover : Maybe HoverRect -> msg
    , onNavigate : Route -> msg
    , onHoverStack : Maybe String -> msg
    , onToggleStack : String -> msg
    }
    -> Maybe String
    -> Maybe HoverRect
    -> Maybe String
    -> Maybe String
    -> Html msg
view handlers openId hoveredRect activeStack pinnedStack =
    let
        hoveredId =
            hoveredRect
                |> Maybe.andThen
                    (\r ->
                        if r.visible then
                            Just r.id

                        else
                            Nothing
                    )

        hasHover =
            hoveredId /= Nothing

        pillTop =
            hoveredRect
                |> Maybe.map .top
                |> Maybe.withDefault 0

        pillHeight =
            hoveredRect
                |> Maybe.map .height
                |> Maybe.withDefault 0

        isPillVisible =
            Maybe.map .visible hoveredRect == Just True

        pillClass =
            (if Maybe.map .animate hoveredRect == Just True then
                "work-slide-bg"

             else
                "work-slide-bg-snap"
            )
                ++ " pointer-events-none absolute inset-x-0 top-0 z-10 box-squircle bg-[var(--tab-bg)]"
    in
    div [ Attr.class "min-w-0" ]
        [ viewStackWhisper handlers activeStack pinnedStack
        , div
            [ Attr.class "relative min-w-0 space-y-1.5"
            , Attr.attribute "data-work-list" "true"
            , Events.onMouseLeave (handlers.onHover Nothing)
            ]
            (div
                [ Attr.id "work-slide-pill"
                , Attr.attribute "aria-hidden" "true"
                , Attr.class pillClass
                , Attr.style "transform" ("translate3d(0, " ++ String.fromFloat pillTop ++ "px, 0)")
                , Attr.style "height" (String.fromFloat pillHeight ++ "px")
                , Attr.style "opacity"
                    (if isPillVisible then
                        "1"

                     else
                        "0"
                    )
                ]
                []
                :: List.map
                    (\item ->
                        let
                            isOpen =
                                openId == Just item.id

                            isHovered =
                                hoveredId == Just item.id

                            isStackMatched =
                                case activeStack of
                                    Just targetTech ->
                                        List.member targetTech item.stack

                                    Nothing ->
                                        False

                            ( accentBg, accentFg ) =
                                accentVars item.accent

                            rowOpacity =
                                case activeStack of
                                    Just _ ->
                                        if isStackMatched || isOpen then
                                            "1"

                                        else
                                            "0.34"

                                    Nothing ->
                                        if hasHover && not isHovered && not isOpen then
                                            "0.45"

                                        else
                                            "1"

                            isDimmed =
                                rowOpacity /= "1"

                            ( bg, fg ) =
                                if isDimmed then
                                    ( "var(--tab-bg)", "var(--tab-fg)" )

                                else
                                    ( accentBg, accentFg )

                            dotBg =
                                bg

                            openWashAttr =
                                if isOpen then
                                    [ Attr.style "background-color" ("color-mix(in srgb, " ++ accentBg ++ " 7%, var(--tab-bg))") ]

                                else
                                    []

                            clearStackButton =
                                case ( isOpen, pinnedStack ) of
                                    ( True, Just s ) ->
                                        [ button
                                            [ Attr.type_ "button"
                                            , Attr.tabindex 0
                                            , Attr.attribute "aria-label" ("Clear " ++ s ++ " stack filter")
                                            , Events.stopPropagationOn "click" (Decode.succeed ( handlers.onToggleStack s, True ))
                                            , Attr.class ("pill-squircle px-1.5 py-0.5 font-mono text-[10px] text-[var(--page-subtle)] hover:text-[var(--page-fg)] hover:bg-[var(--page-bg)]/60 cursor-pointer transition-colors duration-150 " ++ focusRing)
                                            ]
                                            [ text ("× " ++ s) ]
                                        ]

                                    _ ->
                                        []
                        in
                        div
                            ([ Events.on "mouseenter" (hoverRectDecoder item.id handlers.onHover)
                             , Attr.attribute "data-work-item" item.id
                             , Attr.attribute "data-open"
                                (if isOpen then
                                    "true"

                                 else
                                    "false"
                                )
                             , Attr.class
                                ("relative box-squircle transition-[background-color] duration-200"
                                    ++ (if isOpen then
                                            ""

                                        else
                                            " bg-[var(--tab-bg)]/20"
                                       )
                                )
                             ]
                                ++ openWashAttr
                            )
                            [ div
                                [ Attr.class "relative z-20 transition-opacity duration-200"
                                , Attr.style "opacity" rowOpacity
                                ]
                                [ button
                                [ Attr.type_ "button"
                                , Events.onClick (handlers.onToggle item.id)
                                , Attr.attribute "aria-expanded"
                                    (if isOpen then
                                        "true"

                                     else
                                        "false"
                                    )
                                , Attr.class ("w-full px-3.5 py-2.5 flex items-center justify-between gap-3 text-left cursor-pointer rounded-xs " ++ focusRing)
                                ]
                                [ div [ Attr.class "flex items-baseline gap-3 min-w-0" ]
                                    [ div [ Attr.class "flex items-center gap-1.5 shrink-0" ]
                                        (span
                                            [ Attr.attribute "translate" "no"
                                            , Attr.class "work-title-glide text-[14px] font-medium text-[var(--page-fg)] shrink-0 transition-colors duration-200"
                                            ]
                                            [ text item.name ]
                                            :: (if isStackMatched then
                                                    [ span
                                                        [ Attr.class "inline-block size-[5px] rounded-full shrink-0 transition-opacity duration-200"
                                                        , Attr.style "background-color" dotBg
                                                        , Attr.attribute "aria-hidden" "true"
                                                        ]
                                                        []
                                                    ]

                                                else
                                                    []
                                               )
                                        )
                                    , span [ Attr.class "hidden sm:inline text-[13px] text-[var(--page-muted)] truncate transition-colors duration-200" ]
                                        [ text item.summary ]
                                    ]
                                , div [ Attr.class "flex items-center gap-2.5 shrink-0" ]
                                    [ bayerBadge item.tag bg fg
                                    , viewPlusMinusIcon
                                    ]
                                ]
                            , div
                                [ Attr.class "work-drawer-body"
                                , Attr.attribute "data-open"
                                    (if isOpen then
                                        "true"

                                     else
                                        "false"
                                    )
                                ]
                                [ div []
                                    [ div
                                        [ Attr.class "px-3.5 pb-4 pt-1 space-y-3 cursor-pointer"
                                        , Events.on "click"
                                            (Decode.field "target" isInteractiveTarget
                                                |> Decode.andThen
                                                    (\interactive ->
                                                        if interactive then
                                                            Decode.fail "interactive click"

                                                        else
                                                            Decode.succeed (handlers.onToggle item.id)
                                                    )
                                            )
                                        ]
                                        [ viewBayerHairline accentBg
                                        , p
                                            [ Attr.class "work-drawer-reveal text-[13px] leading-relaxed text-[var(--page-muted)] text-pretty"
                                            , Attr.style "--stagger-i" "1"
                                            ]
                                            [ text item.story ]
                                        , ul [ Attr.class "space-y-1.5 text-[12.5px] leading-relaxed text-[var(--page-muted)]" ]
                                            (List.indexedMap
                                                (\idx line ->
                                                    li
                                                        [ Attr.class "work-drawer-reveal flex items-start gap-2"
                                                        , Attr.style "--stagger-i" (String.fromInt (idx + 2))
                                                        ]
                                                        [ span [ Attr.class "font-mono text-[var(--page-subtle)] shrink-0 mt-px", Attr.attribute "aria-hidden" "true" ] [ text "·" ]
                                                        , span [ Attr.class "text-pretty" ] [ text line ]
                                                        ]
                                                )
                                                item.highlights
                                            )
                                        , div
                                            [ Attr.class "work-drawer-reveal pt-1 flex flex-wrap items-center justify-between gap-2"
                                            , Attr.style "--stagger-i" (String.fromInt (2 + List.length item.highlights))
                                            ]
                                            [ div [ Attr.class "flex flex-wrap items-center gap-1.5" ]
                                                (List.map
                                                    (viewStackPill handlers isOpen ( accentBg, accentFg ) activeStack pinnedStack)
                                                    item.stack
                                                    ++ clearStackButton
                                                )
                                            , div [ Attr.class "flex flex-wrap items-center gap-3 shrink-0" ]
                                                ((case item.pageLink of
                                                    Just link ->
                                                        [ a
                                                            [ Attr.href (Route.toPath link.route)
                                                            , onInternalLinkClick (handlers.onNavigate link.route)
                                                            , Attr.tabindex
                                                                (if isOpen then
                                                                    0

                                                                 else
                                                                    -1
                                                                )
                                                            , Attr.class ("morph-link-btn inline-flex items-center gap-1 font-mono text-[11px] text-[var(--page-fg)] hover:underline underline-offset-4 shrink-0 rounded-xs " ++ focusRing)
                                                            ]
                                                            [ span [] [ text link.label ]
                                                            , viewLinkArrow False
                                                            ]
                                                        ]

                                                    Nothing ->
                                                        []
                                                 )
                                                    ++ [ a
                                                            [ Attr.href item.url
                                                            , Attr.target "_blank"
                                                            , Attr.rel "noopener noreferrer"
                                                            , Attr.tabindex
                                                                (if isOpen then
                                                                    0

                                                                else
                                                                    -1
                                                                )
                                                            , Attr.class ("morph-link-btn inline-flex items-center gap-1 font-mono text-[11px] text-[var(--page-fg)] hover:underline underline-offset-4 shrink-0 rounded-xs " ++ focusRing)
                                                            ]
                                                            [ span [] [ text item.repo ]
                                                            , viewLinkArrow True
                                                            ]
                                                       ]
                                                )
                                            ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                    )
                    projects
            )
        ]


viewStackWhisper :
    { a | onToggleStack : String -> msg }
    -> Maybe String
    -> Maybe String
    -> Html msg
viewStackWhisper handlers activeStack pinnedStack =
    div
        [ Attr.class "work-stack-whisper"
        , Attr.attribute "data-visible"
            (if activeStack /= Nothing then
                "true"

             else
                "false"
            )
        ]
        [ div [ Attr.class "overflow-hidden" ]
            (case activeStack of
                Just stackName ->
                    let
                        matchCount =
                            List.length (List.filter (\p -> List.member stackName p.stack) projects)

                        countText =
                            String.fromInt matchCount ++ " / " ++ String.fromInt (List.length projects)
                    in
                    [ div [ Attr.class "pb-2 flex items-center justify-between gap-2" ]
                        [ div [ Attr.class "flex items-center gap-2 min-w-0" ]
                            [ bayerBadge stackName "var(--callout-note-bg)" "var(--callout-note-fg)"
                            , span [ Attr.class "font-mono text-[10px] tabular-nums text-[var(--page-subtle)]" ]
                                [ text countText ]
                            ]
                        , case pinnedStack of
                            Just s ->
                                button
                                    [ Attr.type_ "button"
                                    , Attr.attribute "aria-label" ("Clear " ++ s ++ " stack filter")
                                    , Events.onClick (handlers.onToggleStack s)
                                    , Attr.class ("pill-squircle px-2 py-0.5 font-mono text-[10px] text-[var(--page-subtle)] hover:text-[var(--page-fg)] hover:bg-[var(--tab-bg)]/60 cursor-pointer transition-colors duration-150 shrink-0 " ++ focusRing)
                                    ]
                                    [ text "× Clear" ]

                            Nothing ->
                                text ""
                        ]
                    ]

                Nothing ->
                    []
            )
        ]


bayerRowThreshold : Int -> Float
bayerRowThreshold x =
    case modBy 4 x of
        0 ->
            0.125

        1 ->
            0.625

        2 ->
            0.375

        _ ->
            0.875


isBayerHairlineLit : Int -> Bool
isBayerHairlineLit x =
    if x < 30 then
        (toFloat (x + 1) / 31.0) >= bayerRowThreshold x

    else if x < 90 then
        True

    else
        let
            mirroredX =
                119 - x
        in
        (toFloat (mirroredX + 1) / 31.0) >= bayerRowThreshold mirroredX


bayerHairlineSpans : List ( Int, Int )
bayerHairlineSpans =
    let
        step x acc =
            if isBayerHairlineLit x then
                case acc of
                    ( start, len ) :: rest ->
                        if start + len == x then
                            ( start, len + 1 ) :: rest

                        else
                            ( x, 1 ) :: acc

                    [] ->
                        [ ( x, 1 ) ]

            else
                acc
    in
    List.foldl step [] (List.range 0 119)
        |> List.reverse


viewBayerHairline : String -> Html msg
viewBayerHairline accentBg =
    svg
        [ SvgAttr.viewBox "0 0 120 1"
        , SvgAttr.preserveAspectRatio "none"
        , Attr.attribute "shape-rendering" "crispEdges"
        , SvgAttr.class "work-drawer-reveal block w-full h-px mb-2.5 opacity-45"
        , Attr.style "--stagger-i" "0"
        , Attr.style "color" accentBg
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        (List.map
            (\( x, w ) ->
                rect
                    [ SvgAttr.x (String.fromInt x)
                    , SvgAttr.y "0"
                    , SvgAttr.width (String.fromInt w)
                    , SvgAttr.height "1"
                    , SvgAttr.fill "currentColor"
                    ]
                    []
            )
            bayerHairlineSpans
        )


viewStackPill :
    { a | onHoverStack : Maybe String -> msg, onToggleStack : String -> msg }
    -> Bool
    -> ( String, String )
    -> Maybe String
    -> Maybe String
    -> String
    -> Html msg
viewStackPill handlers isOpen ( accentBg, accentFg ) activeStack pinnedStack tech =
    let
        isMatched =
            activeStack == Just tech

        isPinned =
            pinnedStack == Just tech

        stateAttrs =
            if isMatched then
                [ Attr.class ("pill-squircle px-2 py-0.5 font-mono text-[10px] font-medium cursor-pointer transition-colors duration-150 " ++ focusRing)
                , Attr.style "background-color" accentBg
                , Attr.style "color" accentFg
                ]

            else
                [ Attr.class ("pill-squircle px-2 py-0.5 bg-[var(--page-bg)]/60 text-[var(--page-muted)] hover:bg-[var(--tab-bg)] hover:text-[var(--page-fg)] font-mono text-[10px] cursor-pointer transition-colors duration-150 " ++ focusRing) ]
    in
    button
        ([ Attr.type_ "button"
         , Attr.tabindex
            (if isOpen then
                0

             else
                -1
            )
         , Attr.attribute "aria-pressed"
            (if isPinned then
                "true"

             else
                "false"
            )
         , Events.stopPropagationOn "click" (Decode.succeed ( handlers.onToggleStack tech, True ))
         , Events.onMouseEnter (handlers.onHoverStack (Just tech))
         , Events.onMouseLeave (handlers.onHoverStack Nothing)
         ]
            ++ stateAttrs
        )
        [ text tech ]


viewPlusMinusIcon : Html msg
viewPlusMinusIcon =
    svg
        [ SvgAttr.viewBox "0 0 12 12"
        , SvgAttr.fill "none"
        , SvgAttr.class "work-plus-icon w-3 h-3 text-[var(--page-subtle)] shrink-0 overflow-visible"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ path
            [ SvgAttr.d "M2.5 6H9.5"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            ]
            []
        , path
            [ SvgAttr.d "M6 2.5V9.5"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.class "work-plus-v"
            ]
            []
        ]


viewLinkArrow : Bool -> Html msg
viewLinkArrow isDiagonal =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class
            ("size-3 shrink-0 overflow-visible"
                ++ (if isDiagonal then
                        " -rotate-45"

                    else
                        ""
                   )
            )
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


bayerBadge : String -> String -> String -> Html msg
bayerBadge label bgColor fgColor =
    span [ Attr.class "inline-flex items-stretch h-[20px] font-mono text-[10px] tracking-[0.06em] shrink-0" ]
        [ span
            [ Attr.class "work-badge-shimmer inline-flex items-center pl-2 pr-1.5 leading-none font-medium transition-colors duration-200"
            , Attr.style "background-color" bgColor
            , Attr.style "color" fgColor
            ]
            [ text label ]
        , span
            [ Attr.class "work-badge-tail inline-flex items-stretch transition-colors duration-200"
            , Attr.style "color" bgColor
            ]
            [ svg
                [ SvgAttr.viewBox "0 0 6 6"
                , SvgAttr.preserveAspectRatio "none"
                , SvgAttr.class "block w-4 h-full -ml-px shrink-0"
                , Attr.attribute "shape-rendering" "crispEdges"
                , Attr.attribute "aria-hidden" "true"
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
            ]
        ]

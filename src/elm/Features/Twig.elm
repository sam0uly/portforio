module Features.Twig exposing
    ( DocPage
    , Model
    , Msg
    , UpdateEffect
    , ViewConfig
    , clearCopiedCode
    , clearCopiedHeading
    , decodeDocs
    , ensureLoaded
    , findBySlug
    , init
    , setActiveHeading
    , update
    , viewDesktopDocsWing
    , viewDocPage
    , viewLanding
    , viewMobileDocsOverlay
    )

import Data.HeadingId as HeadingId exposing (HeadingId)
import Data.Theme exposing (Theme(..))
import Effects.TocWingMorph as TocWingMorph
import Features.Blog as Blog
import Html exposing (Html, a, button, code, div, h1, h3, img, nav, p, section, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Http
import Json.Decode as Decode exposing (Decoder)
import Svg exposing (path, rect, svg)
import Svg.Attributes as SvgAttr


type alias DocPage =
    { slug : String
    , dataKey : String
    , title : String
    , section : String
    , order : Int
    , sha : String
    , accent : String
    , lead : String
    , description : String
    , art : String
    , toc : List Blog.TocItem
    , blocks : List Blog.Block
    }


type MobileTab
    = MobileToc
    | MobilePages


type alias Model =
    { docs : List DocPage
    , activeHeading : Maybe HeadingId
    , mobileOpen : Bool
    , mobileTab : MobileTab
    , copiedCode : Maybe String
    , copiedHeading : Maybe HeadingId
    }


type Msg
    = ToggleMobileOverlay
    | SetMobileTab MobileTab
    | JumpToHeading HeadingId
    | CopyCode String
    | CopyHeadingLink HeadingId
    | GotDocBlocks String (Result Http.Error (List Blog.Block))


type alias UpdateEffect =
    { scrollTo : Maybe HeadingId
    , copyText : Maybe String
    , copyHeading : Maybe HeadingId
    }


type alias ViewConfig msg =
    { toMsg : Msg -> msg
    , onBackHome : msg
    , onOpenTwigLanding : msg
    , onOpenDoc : String -> msg
    , onToggleTheme : msg
    , onToggleMotion : msg
    , theme : Theme
    , motionPlaying : Bool
    , currentYear : String
    }


init : List DocPage -> Model
init docs =
    { docs = List.sortBy .order docs
    , activeHeading = Nothing
    , mobileOpen = False
    , mobileTab = MobileToc
    , copiedCode = Nothing
    , copiedHeading = Nothing
    }


ensureLoaded : String -> Model -> Cmd Msg
ensureLoaded slug model =
    case findBySlug slug model of
        Just doc ->
            if List.isEmpty doc.blocks then
                let
                    key =
                        if String.isEmpty slug then
                            "index"

                        else
                            slug
                in
                Http.get
                    { url = "/twig-data/" ++ key ++ ".json"
                    , expect = Http.expectJson (GotDocBlocks slug) (Decode.list Blog.decodeBlock)
                    }

            else
                Cmd.none

        Nothing ->
            Cmd.none


findBySlug : String -> Model -> Maybe DocPage
findBySlug slug model =
    List.filter (\doc -> doc.slug == slug) model.docs
        |> List.head


setActiveHeading : HeadingId -> Model -> Model
setActiveHeading headingId model =
    if model.activeHeading == Just headingId then
        model

    else
        { model | activeHeading = Just headingId }


clearCopiedCode : Model -> Model
clearCopiedCode model =
    { model | copiedCode = Nothing }


clearCopiedHeading : Model -> Model
clearCopiedHeading model =
    { model | copiedHeading = Nothing }


noEffect : UpdateEffect
noEffect =
    { scrollTo = Nothing, copyText = Nothing, copyHeading = Nothing }


update : Msg -> Model -> ( Model, UpdateEffect )
update msg model =
    case msg of
        ToggleMobileOverlay ->
            ( { model | mobileOpen = not model.mobileOpen }, noEffect )

        SetMobileTab tab ->
            ( { model | mobileTab = tab }, noEffect )

        JumpToHeading headingId ->
            ( { model | activeHeading = Just headingId, mobileOpen = False }
            , { scrollTo = Just headingId, copyText = Nothing, copyHeading = Nothing }
            )

        CopyCode snippet ->
            ( { model | copiedCode = Just snippet }
            , { scrollTo = Nothing, copyText = Just snippet, copyHeading = Nothing }
            )

        CopyHeadingLink headingId ->
            ( { model | copiedHeading = Just headingId }
            , { scrollTo = Just headingId, copyText = Nothing, copyHeading = Just headingId }
            )

        GotDocBlocks slug (Ok loadedBlocks) ->
            let
                nextDocs =
                    List.map
                        (\d ->
                            if d.slug == slug then
                                { d | blocks = loadedBlocks }

                            else
                                d
                        )
                        model.docs
            in
            ( { model | docs = nextDocs }, noEffect )

        GotDocBlocks _ (Err _) ->
            ( model, noEffect )


decodeDocs : Decoder (List DocPage)
decodeDocs =
    Decode.list decodeDocPage


decodeDocPage : Decoder DocPage
decodeDocPage =
    Decode.map8
        (\slug dataKey title sectionName order sha accent lead ->
            DocPage slug dataKey title sectionName order sha accent lead
        )
        (Decode.field "slug" Decode.string)
        (Decode.field "dataKey" Decode.string)
        (Decode.field "title" Decode.string)
        (Decode.field "section" Decode.string)
        (Decode.field "order" Decode.int)
        (Decode.field "sha" Decode.string)
        (Decode.field "accent" Decode.string)
        (Decode.field "lead" Decode.string)
        |> Decode.andThen
            (\buildDoc ->
                Decode.map4 buildDoc
                    (Decode.field "description" Decode.string)
                    (Decode.field "art" Decode.string)
                    (Decode.field "toc" (Decode.list decodeTocItem))
                    (Decode.oneOf
                        [ Decode.field "blocks" (Decode.list Blog.decodeBlock)
                        , Decode.succeed []
                        ]
                    )
            )


decodeTocItem : Decoder Blog.TocItem
decodeTocItem =
    Decode.map3 (\id label level -> { id = id, text = label, level = level })
        (Decode.field "id" HeadingId.decoder)
        (Decode.field "text" Decode.string)
        (Decode.field "level" Decode.int)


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


docHref : String -> String
docHref slug =
    if String.isEmpty slug then
        "/twig/docs"

    else
        "/twig/docs/" ++ slug


extractDocSlug : String -> String
extractDocSlug href =
    let
        withoutHash =
            case String.split "#" href of
                first :: _ ->
                    first

                [] ->
                    href

        stripped =
            if String.startsWith "/twig/docs/" withoutHash then
                String.dropLeft 11 withoutHash

            else if withoutHash == "/twig/docs" then
                ""

            else
                withoutHash
    in
    if String.endsWith "/" stripped then
        String.dropRight 1 stripped

    else
        stripped


navigateHref : ViewConfig msg -> String -> msg
navigateHref config href =
    if href == "/twig" then
        config.onOpenTwigLanding

    else if String.startsWith "/twig/docs" href then
        config.onOpenDoc (extractDocSlug href)

    else
        config.onBackHome


padTwo : Int -> String
padTwo n =
    if n < 10 then
        "0" ++ String.fromInt n

    else
        String.fromInt n


groupBySection : List DocPage -> List ( String, List DocPage )
groupBySection docs =
    let
        sorted =
            List.sortBy .order docs

        insertDoc doc acc =
            case acc of
                [] ->
                    [ ( doc.section, [ doc ] ) ]

                ( sec, items ) :: rest ->
                    if sec == doc.section then
                        ( sec, items ++ [ doc ] ) :: rest

                    else
                        ( sec, items ) :: insertDoc doc rest
    in
    List.foldl insertDoc [] sorted


adjacentDocs : String -> List DocPage -> ( Maybe DocPage, Maybe DocPage )
adjacentDocs slug docs =
    let
        sorted =
            List.sortBy .order docs

        go prev rest =
            case rest of
                [] ->
                    ( Nothing, Nothing )

                current :: tail ->
                    if current.slug == slug then
                        ( prev, List.head tail )

                    else
                        go (Just current) tail
    in
    go Nothing sorted


installCommand : String
installCommand =
    "go install samouly.fun/twig@latest"


footerConfig : ViewConfig msg -> { onToggleTheme : msg, onToggleMotion : msg, theme : Theme, motionPlaying : Bool, currentYear : String }
footerConfig config =
    { onToggleTheme = config.onToggleTheme
    , onToggleMotion = config.onToggleMotion
    , theme = config.theme
    , motionPlaying = config.motionPlaying
    , currentYear = config.currentYear
    }


viewLanding : ViewConfig msg -> Model -> Html msg
viewLanding config model =
    div [ Attr.class "flex flex-col pointer-events-auto" ]
        [ viewLandingHero config model
        , viewLandingWhy
        , Blog.viewFooterUtilityBar (footerConfig config) "/" "Back to portfolio" config.onBackHome
        ]


viewLandingHero : ViewConfig msg -> Model -> Html msg
viewLandingHero config model =
    let
        isCopied =
            model.copiedCode == Just installCommand
    in
    section
        [ Attr.id "twig-header"
        , Attr.attribute "aria-labelledby" "twig-heading"
        , Attr.class "scroll-mt-8 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ Blog.viewVerticalLabel "Twig"
        , div [ Attr.class "min-w-0 sm:pt-1 space-y-5" ]
            [ div [ Attr.class "flex flex-wrap items-center justify-between gap-x-4 gap-y-3" ]
                [ h1
                    [ Attr.id "twig-heading"
                    , Attr.attribute "translate" "no"
                    , Attr.class "font-display font-semibold text-3xl sm:text-[2.375rem] leading-[1.06] tracking-[-0.035em] text-[var(--page-fg)]"
                    ]
                    [ text "twig" ]
                , div [ Attr.class "flex flex-wrap items-center gap-2" ]
                    [ a
                        [ Attr.href "/"
                        , onInternalLinkClick config.onBackHome
                        , Attr.class
                            ("group inline-flex items-center gap-x-1.5 px-3 py-1.5 shrink-0 btn-squircle bg-[#8b75ff]/12 hover:bg-[#8b75ff]/22 font-mono text-xs text-[var(--callout-note-bg)] light:text-[#443299] transition-colors duration-150 "
                                ++ focusRing
                            )
                        ]
                        [ chevronLeftIcon
                        , span [] [ text "Home" ]
                        ]
                    , a
                        [ Attr.href "/twig/docs"
                        , onInternalLinkClick (config.onOpenDoc "")
                        , Attr.class
                            ("group inline-flex items-center gap-x-1.5 px-3.5 py-1.5 shrink-0 btn-squircle bg-[var(--page-fg)] text-[var(--page-bg)] hover:opacity-90 font-mono text-xs font-medium transition-opacity duration-150 "
                                ++ focusRing
                            )
                        ]
                        [ span [] [ text "Read docs" ]
                        , span [ Attr.class "transition-transform duration-200 ease-out group-hover:translate-x-0.5", Attr.attribute "aria-hidden" "true" ] [ text "→" ]
                        ]
                    , a
                        [ Attr.href "https://github.com/samouly/twig"
                        , Attr.target "_blank"
                        , Attr.rel "noopener noreferrer"
                        , Attr.class
                            ("inline-flex items-center gap-x-1 px-3 py-1.5 shrink-0 btn-squircle bg-[var(--surface-2)] hover:bg-[var(--tab-bg)] font-mono text-xs text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 "
                                ++ focusRing
                            )
                        ]
                        [ span [] [ text "GitHub" ]
                        , span [ Attr.attribute "aria-hidden" "true" ] [ text "↗" ]
                        ]
                    ]
                ]
            , div [ Attr.class "flex flex-col-reverse sm:flex-row sm:items-center gap-4 sm:gap-6" ]
                [ p [ Attr.class "min-w-0 flex-1 text-[14.5px] sm:text-[15.5px] leading-relaxed text-pretty text-[var(--page-muted)]" ]
                    [ text "A live terminal diff viewer for working trees bigger than your screen. Watches your repo while you edit, pages million-line diffs, stages line-by-line with inline review notes, and ships as a single static "
                    , span [ Attr.attribute "translate" "no", Attr.class "text-[var(--page-fg)]" ] [ text "Go" ]
                    , text " binary."
                    ]
                , div [ Attr.class "shrink-0 self-start sm:self-center w-44 sm:w-48 box-squircle bg-[#050505] light:bg-[#0e0e12] px-3.5 py-2.5 overflow-hidden" ]
                    [ img
                        [ Attr.src "/images/twig-logo.png"
                        , Attr.alt "twig hand-drawn wordmark"
                        , Attr.class "block w-full h-auto select-none pointer-events-none"
                        , Attr.attribute "decoding" "async"
                        ]
                        []
                    ]
                ]
            , div [ Attr.class "relative box-squircle bg-[var(--code-bg)] overflow-hidden" ]
                [ div [ Attr.class "flex items-center justify-between gap-x-3 py-2.5 pl-3.5 pr-2" ]
                    [ div [ Attr.class "min-w-0 flex items-center gap-x-2.5 overflow-x-auto scroll-clean font-mono text-[12.5px] sm:text-[13px]" ]
                        [ span [ Attr.class "select-none text-[var(--page-subtle)]" ] [ text "$" ]
                        , code [ Attr.attribute "translate" "no", Attr.class "whitespace-nowrap text-[var(--page-fg)]" ]
                            [ text installCommand ]
                        ]
                    , button
                        [ Attr.type_ "button"
                        , Events.onClick (config.toMsg (CopyCode installCommand))
                        , Attr.attribute "aria-label"
                            (if isCopied then
                                "Copied install command"

                             else
                                "Copy install command"
                            )
                        , Attr.class
                            ("shrink-0 inline-flex items-center justify-center size-8 btn-squircle transition-colors duration-150 cursor-pointer "
                                ++ (if isCopied then
                                        "text-[var(--page-fg)] bg-[var(--tab-bg)]"

                                    else
                                        "text-[var(--page-subtle)] hover:text-[var(--page-fg)] hover:bg-[var(--tab-bg)]"
                                   )
                                ++ " "
                                ++ focusRing
                            )
                        ]
                        [ Blog.viewCopyIcon isCopied ]
                    ]
                ]
            ]
        ]


viewLandingWhy : Html msg
viewLandingWhy =
    section
        [ Attr.id "twig-why"
        , Attr.attribute "aria-labelledby" "twig-why-heading"
        , Attr.class "scroll-mt-8 mt-12 sm:mt-16 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ Blog.viewVerticalHeading "twig-why-heading" "Why"
        , div [ Attr.class "min-w-0 space-y-2.5" ]
            [ div [ Attr.class "grid grid-cols-1 sm:grid-cols-2 gap-2.5" ]
                [ viewBentoCard
                    "git"
                    "var(--callout-tip-bg)"
                    "var(--callout-tip-fg)"
                    "git does git"
                    "Shells out to your real git binary for every read and mutation. Hooks, GPG signing, worktrees, and credential helpers work without reimplementation."
                , viewBentoCard
                    "engine"
                    "var(--callout-note-bg)"
                    "var(--callout-note-fg)"
                    "anchors + fenwick paging"
                    "Indexed hunk anchors and Fenwick-tree line offsets keep scrolling, folding, and jump navigation instant even across massive diffs."
                , viewBentoCard
                    "workflow"
                    "var(--callout-warn-bg)"
                    "var(--callout-warn-fg)"
                    "cursor-scoped staging & notes"
                    "Stage, unstage, discard, or attach inline review notes directly at the file, hunk, or individual line under your cursor."
                , viewBentoCard
                    "syntax"
                    "var(--tab-bg)"
                    "var(--tab-fg)"
                    "64-language scanner"
                    "Built-in zero-dependency syntax scanner tuned for CharmTone palettes with instant startup and consistent contrast."
                ]
            , div [ Attr.class "box-squircle bg-[var(--surface-1)] px-4 py-3 grid grid-cols-2 sm:grid-cols-4 gap-x-4 gap-y-2.5" ]
                [ viewMetricItem "~11 MB" "static binary"
                , viewMetricItem "~150 ms" "live watch"
                , viewMetricItem "64" "languages"
                , viewMetricItem "0%" "idle CPU"
                ]
            ]
        ]


viewBentoCard : String -> String -> String -> String -> String -> Html msg
viewBentoCard tag badgeBg badgeFg title body =
    div [ Attr.class "box-squircle bg-[var(--surface-1)] p-4 space-y-2" ]
        [ div [ Attr.class "flex items-center justify-between gap-x-2" ]
            [ Blog.viewDitherBadge tag badgeBg badgeFg ]
        , h3 [ Attr.class "font-mono text-[12.5px] font-medium text-[var(--page-fg)]" ]
            [ text title ]
        , p [ Attr.class "text-[13.5px] leading-relaxed text-[var(--page-muted)] text-pretty" ]
            [ text body ]
        ]


viewMetricItem : String -> String -> Html msg
viewMetricItem value label =
    div [ Attr.class "min-w-0" ]
        [ div [ Attr.class "font-mono text-[13.5px] font-medium text-[var(--page-fg)] tabular-nums" ]
            [ text value ]
        , div [ Attr.class "font-mono text-[10.5px] text-[var(--page-subtle)] mt-0.5" ]
            [ text label ]
        ]


viewDocPage : ViewConfig msg -> Model -> String -> Html msg
viewDocPage config model slug =
    case findBySlug slug model of
        Nothing ->
            div [ Attr.class "flex flex-col pointer-events-auto pt-10 xl:pt-0 space-y-6" ]
                [ p [ Attr.class "font-mono text-sm text-[var(--page-subtle)]" ]
                    [ text "Documentation page not found." ]
                , Blog.viewFooterUtilityBar (footerConfig config) "/twig" "Twig overview" config.onOpenTwigLanding
                ]

        Just doc ->
            let
                ( prevDoc, nextDoc ) =
                    adjacentDocs doc.slug model.docs

                articleConfig =
                    { onCopyCode = \snippet -> config.toMsg (CopyCode snippet)
                    , onCopyHeading = Just (\id -> config.toMsg (CopyHeadingLink id))
                    , onNavigateHref = Just (navigateHref config)
                    , theme = config.theme
                    , copiedCode = model.copiedCode
                    , copiedHeading = model.copiedHeading
                    }
            in
            div [ Attr.class "flex flex-col pointer-events-auto pt-10 xl:pt-0" ]
                [ viewDocHeader config doc
                , if List.isEmpty doc.blocks then
                    div [ Attr.class "mt-8 sm:mt-9 py-10 font-mono text-xs text-[var(--page-subtle)]" ]
                        [ text "Loading chapter..." ]

                  else
                    Blog.viewArticleBlocks articleConfig doc.blocks
                , viewAdjacentNav config prevDoc nextDoc
                , Blog.viewFooterUtilityBar (footerConfig config) "/twig" "Twig overview" config.onOpenTwigLanding
                ]


viewDocHeader : ViewConfig msg -> DocPage -> Html msg
viewDocHeader config doc =
    section
        [ Attr.id "doc-header"
        , Attr.attribute "aria-labelledby" "doc-heading"
        , Attr.class "scroll-mt-8 space-y-3"
        ]
        [ div [ Attr.class "flex flex-wrap items-center justify-between gap-x-4 gap-y-2" ]
            [ div [ Attr.class "flex flex-wrap items-center gap-x-2 gap-y-1 font-mono text-[11px] text-[var(--page-subtle)]" ]
                [ a
                    [ Attr.href "/twig"
                    , onInternalLinkClick config.onOpenTwigLanding
                    , Attr.attribute "translate" "no"
                    , Attr.class ("text-[var(--page-fg)] hover:underline decoration-current/35 underline-offset-4 rounded-xs " ++ focusRing)
                    ]
                    [ text "twig" ]
                , span [ Attr.attribute "aria-hidden" "true" ] [ text "·" ]
                , span [] [ text doc.section ]
                , if String.isEmpty doc.sha then
                    Html.text ""

                  else
                    span [ Attr.class "inline-flex items-center gap-x-2" ]
                        [ span [ Attr.attribute "aria-hidden" "true" ] [ text "·" ]
                        , Blog.viewDitherBadge doc.sha "var(--tab-bg)" "var(--tab-fg)"
                        ]
                ]
            , div [ Attr.class "flex items-center gap-x-2" ]
                [ a
                    [ Attr.href "/twig"
                    , onInternalLinkClick config.onOpenTwigLanding
                    , Attr.class
                        ("inline-flex items-center px-2.5 py-1 btn-squircle bg-[var(--surface-2)] hover:bg-[var(--tab-bg)] font-mono text-[11px] text-[var(--page-muted)] hover:text-[var(--page-fg)] transition-colors duration-150 "
                            ++ focusRing
                        )
                    ]
                    [ text "Overview" ]
                , a
                    [ Attr.href "/"
                    , onInternalLinkClick config.onBackHome
                    , Attr.class
                        ("group inline-flex items-center gap-x-1 px-2.5 py-1 btn-squircle bg-[#8b75ff]/12 hover:bg-[#8b75ff]/22 font-mono text-[11px] text-[var(--callout-note-bg)] light:text-[#443299] transition-colors duration-150 "
                            ++ focusRing
                        )
                    ]
                    [ chevronLeftIcon
                    , span [] [ text "Home" ]
                    ]
                ]
            ]
        , h1
            [ Attr.id "doc-heading"
            , Attr.class "font-display font-semibold text-2xl sm:text-[2rem] leading-[1.12] tracking-[-0.03em] text-balance text-[var(--page-fg)]"
            ]
            [ text doc.title ]
        , p [ Attr.class "text-[14.5px] leading-relaxed text-pretty text-[var(--page-muted)]" ]
            [ text doc.lead ]
        , div
            [ Attr.attribute "role" "separator"
            , Attr.class "pt-4 pb-1 flex items-center justify-center text-[var(--page-subtle)]/65"
            ]
            [ Blog.viewDitherHeaderDivider ]
        ]


viewAdjacentNav : ViewConfig msg -> Maybe DocPage -> Maybe DocPage -> Html msg
viewAdjacentNav config prevDoc nextDoc =
    if prevDoc == Nothing && nextDoc == Nothing then
        Html.text ""

    else
        div [ Attr.class "mt-10 space-y-5" ]
            [ div
                [ Attr.attribute "role" "separator"
                , Attr.class "flex items-center justify-center text-[var(--page-subtle)]/65"
                ]
                [ Blog.viewDitherHeaderDivider ]
            , div [ Attr.class "grid grid-cols-1 sm:grid-cols-2 gap-4" ]
                [ case prevDoc of
                    Just prev ->
                        a
                            [ Attr.href (docHref prev.slug)
                            , onInternalLinkClick (config.onOpenDoc prev.slug)
                            , Attr.class ("group min-w-0 flex flex-col items-start gap-1 rounded-xs " ++ focusRing)
                            ]
                            [ span [ Attr.class "inline-flex items-center gap-1.5 font-mono text-[10px] uppercase tracking-[0.16em] text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150" ]
                                [ chevronLeftIcon
                                , span [] [ text "Previous" ]
                                ]
                            , span [ Attr.class "text-sm font-medium text-[var(--page-muted)] group-hover:text-[var(--page-fg)] transition-colors duration-150 text-pretty" ]
                                [ text prev.title ]
                            , span [ Attr.class "w-full truncate text-xs text-[var(--page-subtle)]" ]
                                [ text prev.lead ]
                            ]

                    Nothing ->
                        div [] []
                , case nextDoc of
                    Just next ->
                        a
                            [ Attr.href (docHref next.slug)
                            , onInternalLinkClick (config.onOpenDoc next.slug)
                            , Attr.class ("group min-w-0 flex flex-col items-start sm:items-end sm:text-right gap-1 rounded-xs " ++ focusRing)
                            ]
                            [ span [ Attr.class "inline-flex items-center gap-1.5 font-mono text-[10px] uppercase tracking-[0.16em] text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150" ]
                                [ span [] [ text "Next" ]
                                , chevronRightIcon
                                ]
                            , span [ Attr.class "text-sm font-medium text-[var(--page-muted)] group-hover:text-[var(--page-fg)] transition-colors duration-150 text-pretty" ]
                                [ text next.title ]
                            , span [ Attr.class "w-full truncate text-xs text-[var(--page-subtle)]" ]
                                [ text next.lead ]
                            ]

                    Nothing ->
                        div [] []
                ]
            ]


viewDesktopDocsWing : ViewConfig msg -> Float -> List (Html.Attribute msg) -> Html msg -> Model -> String -> Html msg
viewDesktopDocsWing config morphProgress tintStyle overlayHtml model currentSlug =
    let
        hasDocs =
            not (List.isEmpty model.docs)

        e =
            if hasDocs then
                clamp 0.0 1.08 morphProgress

            else
                0.0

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

        maybeCurrentDoc =
            findBySlug currentSlug model

        totalDocs =
            List.length model.docs

        currentOrder =
            maybeCurrentDoc
                |> Maybe.map .order
                |> Maybe.withDefault 1

        activeHeadingId =
            case model.activeHeading of
                Just hid ->
                    Just hid

                Nothing ->
                    maybeCurrentDoc
                        |> Maybe.andThen (.toc >> List.head >> Maybe.map .id)
    in
    if not isVisible then
        Html.text ""

    else
        div
            ([ Attr.id "desktop-twig-wing"
             , Attr.attribute "data-grainient-shield" "true"
             , Attr.attribute "aria-label" "Twig documentation navigation"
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
                ([ Attr.id "twig-wing-inner"
                 , Attr.class "relative z-10 isolate flex-1 min-h-0 flex flex-col toc-wing-squircle"
                 , Attr.style "opacity" (String.fromFloat contentAlpha)
                 , Attr.style "transform" ("translate3d(" ++ String.fromFloat slidePx ++ "px, 0, 0)")
                 ]
                    ++ clipStyle
                )
                [ div [ Attr.class "flex-1 min-h-0 flex flex-col px-4 pt-4 pb-3 text-[var(--page-fg)]" ]
                    [ div [ Attr.class "flex items-center justify-between gap-x-2 mb-1.5 shrink-0" ]
                        [ Blog.viewDitherBadge "DOCS" "var(--tab-bg)" "var(--tab-fg)"
                        , span [ Attr.class "font-mono text-[10px] text-[var(--page-subtle)] tabular-nums" ]
                            [ text (padTwo currentOrder ++ "/" ++ padTwo totalDocs) ]
                        ]
                    , div [ Attr.class "relative flex-1 min-h-0" ]
                        [ nav
                            [ Attr.id "desktop-twig-nav"
                            , Attr.attribute "data-local-scroll" "true"
                            , Attr.class "relative z-0 h-full overflow-y-auto scroll-clean py-9 pr-1"
                            ]
                            (List.map
                                (viewDesktopTreeSection config currentSlug activeHeadingId)
                                (groupBySection model.docs)
                            )
                        , div
                            ([ Attr.class "pointer-events-none select-none absolute inset-x-0 top-0 h-9 z-20 pblur" ]
                                ++ tintStyle
                            )
                            [ Html.node "i" [] [], Html.node "i" [] [] ]
                        , div
                            ([ Attr.class "pointer-events-none select-none absolute inset-x-0 bottom-0 h-9 z-20 pblur pblur-bottom" ]
                                ++ tintStyle
                            )
                            [ Html.node "i" [] [], Html.node "i" [] [] ]
                        ]
                    ]
                , if e > 0.995 then
                    overlayHtml

                  else
                    Html.text ""
                ]
            ]


viewDesktopTreeSection : ViewConfig msg -> String -> Maybe HeadingId -> ( String, List DocPage ) -> Html msg
viewDesktopTreeSection config currentSlug activeHeadingId ( sectionName, pages ) =
    div [ Attr.class "pb-2.5 last:pb-0" ]
        [ div [ Attr.class "px-1.5 pt-1.5 pb-1 font-mono text-[9.5px] uppercase tracking-[0.14em] text-[var(--page-subtle)]/80" ]
            [ text sectionName ]
        , div [ Attr.class "space-y-0.5" ]
            (List.map (viewDesktopTreePage config currentSlug activeHeadingId) pages)
        ]


viewDesktopTreePage : ViewConfig msg -> String -> Maybe HeadingId -> DocPage -> Html msg
viewDesktopTreePage config currentSlug activeHeadingId doc =
    let
        isCurrent =
            doc.slug == currentSlug
    in
    div []
        [ a
            [ Attr.href (docHref doc.slug)
            , onInternalLinkClick (config.onOpenDoc doc.slug)
            , Attr.attribute "aria-current"
                (if isCurrent then
                    "page"

                 else
                    "false"
                )
            , Attr.class
                ("group/page flex items-center gap-x-2 w-full px-2 py-1 btn-squircle text-[11.5px] leading-snug transition-colors duration-150 "
                    ++ (if isCurrent then
                            "bg-[var(--surface-2)] text-[var(--page-fg)] font-medium"

                        else
                            "text-[var(--page-subtle)] hover:text-[var(--page-fg)] hover:bg-[var(--surface-2)]/50"
                       )
                    ++ " "
                    ++ focusRing
                )
            ]
            [ span [ Attr.class "min-w-0 flex-1 truncate" ] [ text doc.title ]
            , span [ Attr.class "shrink-0 font-mono text-[9.5px] text-[var(--page-subtle)]/75 tabular-nums" ]
                [ text (padTwo doc.order) ]
            ]
        , if List.isEmpty doc.toc then
            Html.text ""

          else
            div
                [ Attr.class "work-drawer-body"
                , Attr.attribute "data-open"
                    (if isCurrent then
                        "true"

                     else
                        "false"
                    )
                , Attr.attribute "aria-hidden"
                    (if isCurrent then
                        "false"

                     else
                        "true"
                    )
                ]
                [ div []
                    [ div [ Attr.class "ml-2.5 pl-2.5 my-1 border-l border-[var(--page-line)] space-y-0.5" ]
                        (List.map (viewWingTocItem config "dtwig" isCurrent activeHeadingId) doc.toc)
                    ]
                ]
        ]


viewWingTocItem : ViewConfig msg -> String -> Bool -> Maybe HeadingId -> Blog.TocItem -> Html msg
viewWingTocItem config idPrefix isInteractive activeId item =
    let
        isActive =
            isInteractive && Just item.id == activeId

        idStr =
            HeadingId.toString item.id

        isSub =
            item.level >= 3

        indentClass =
            if item.level >= 4 then
                "pl-2.5 text-[10.5px]"

            else if item.level == 3 then
                "pl-1.5 text-[11px]"

            else
                "text-[11px]"

        tocIdAttrs =
            if isInteractive then
                [ Attr.id (idPrefix ++ "-" ++ idStr)
                , Attr.attribute "data-toc-id" idStr
                ]

            else
                [ Attr.tabindex -1 ]
    in
    button
        ([ Attr.type_ "button"
         , Events.onClick (config.toMsg (JumpToHeading item.id))
         , Attr.class
            ("group/toc flex items-start gap-1.5 w-full text-left py-1 leading-snug transition-colors duration-150 rounded-xs cursor-pointer "
                ++ (if isActive then
                        "text-[var(--page-fg)] font-medium"

                    else
                        "text-[var(--page-subtle)] hover:text-[var(--page-fg)]"
                   )
                ++ " "
                ++ focusRing
            )
         ]
            ++ tocIdAttrs
        )
        [ span [ Attr.class "shrink-0 w-2.5 flex items-center justify-center pt-[3.5px]" ]
            [ tocRailPixel isActive isSub ]
        , span [ Attr.class ("min-w-0 flex-1 " ++ indentClass) ]
            [ text item.text ]
        ]


viewMobileDocsOverlay : ViewConfig msg -> List (Html.Attribute msg) -> Model -> String -> Html msg
viewMobileDocsOverlay config tintStyle model currentSlug =
    case findBySlug currentSlug model of
        Nothing ->
            Html.text ""

        Just doc ->
            let
                totalDocs =
                    List.length model.docs

                activeHeadingId =
                    case model.activeHeading of
                        Just hid ->
                            Just hid

                        Nothing ->
                            doc.toc |> List.head |> Maybe.map .id

                grouped =
                    groupBySection model.docs

                mobileTabIdx =
                    case model.mobileTab of
                        MobileToc ->
                            0

                        MobilePages ->
                            1
            in
            div
                [ Attr.id "mobile-twig-overlay"
                , Attr.class
                    ("xl:hidden absolute inset-x-0 top-0 z-25 pl-5 pr-7 sm:px-10 pt-2 "
                        ++ (if model.mobileOpen then
                                "pb-3"

                            else
                                ""
                           )
                    )
                ]
                [ if model.mobileOpen then
                    div
                        ([ Attr.class "pointer-events-none select-none absolute inset-x-0 top-0 -bottom-8 z-0 sheet-squircle-shape pblur pblur-toc-open" ]
                            ++ tintStyle
                        )
                        [ Html.node "i" [] [], Html.node "i" [] [] ]

                  else
                    div
                        ([ Attr.class "pointer-events-none select-none absolute inset-x-0 top-0 -bottom-7 z-0 sheet-squircle-shape pblur" ]
                            ++ tintStyle
                        )
                        [ Html.node "i" [] [], Html.node "i" [] [] ]
                , button
                    [ Attr.id "mobile-twig-toggle"
                    , Attr.type_ "button"
                    , Events.onClick (config.toMsg ToggleMobileOverlay)
                    , Attr.attribute "aria-expanded"
                        (if model.mobileOpen then
                            "true"

                         else
                            "false"
                        )
                    , Attr.class
                        ("relative z-10 group w-full flex items-center justify-between gap-x-3 py-2 min-h-11 sm:min-h-10 text-left rounded-xs cursor-pointer "
                            ++ focusRing
                        )
                    ]
                    [ div [ Attr.class "flex items-center gap-x-2.5 min-w-0" ]
                        [ span [ Attr.class "shrink-0" ]
                            [ Blog.viewDitherBadge "DOCS" "var(--tab-bg)" "var(--tab-fg)" ]
                        , span [ Attr.class "truncate text-[13px] font-medium text-[var(--page-fg)]" ]
                            [ text doc.title ]
                        ]
                    , div [ Attr.class "shrink-0 flex items-center gap-x-2 text-[var(--page-subtle)] group-hover:text-[var(--page-fg)] transition-colors duration-150" ]
                        [ span [ Attr.class "font-mono text-[11px] tabular-nums" ]
                            [ text (padTwo doc.order ++ "/" ++ padTwo totalDocs) ]
                        , chevronDownIcon model.mobileOpen
                        ]
                    ]
                , div
                    [ Attr.class "relative z-10 work-drawer-body"
                    , Attr.attribute "data-open"
                        (if model.mobileOpen then
                            "true"

                         else
                            "false"
                        )
                    , Attr.attribute "aria-hidden"
                        (if model.mobileOpen then
                            "false"

                         else
                            "true"
                        )
                    ]
                    [ div []
                        [ div [ Attr.class "pt-1 mb-2" ]
                            [ viewMobileSlidingTabs
                                model.mobileOpen
                                mobileTabIdx
                                ( "TOC", config.toMsg (SetMobileTab MobileToc) )
                                ( "Pages", config.toMsg (SetMobileTab MobilePages) )
                            ]
                        , nav
                            [ Attr.id "mobile-twig-nav"
                            , Attr.attribute "aria-label" "Twig documentation navigation"
                            , Attr.class "max-h-[38dvh] overflow-y-auto scroll-clean py-2 pb-4 toc-nav-fade"
                            ]
                            (case model.mobileTab of
                                MobileToc ->
                                    if List.isEmpty doc.toc then
                                        [ p [ Attr.class "py-2 font-mono text-xs text-[var(--page-subtle)]" ]
                                            [ text "No headings on this page." ]
                                        ]

                                    else
                                        [ div [ Attr.class "grid grid-cols-1 sm:grid-cols-2 gap-x-6 gap-y-0.5" ]
                                            (List.map (viewWingTocItem config "mtwig" model.mobileOpen activeHeadingId) doc.toc)
                                        ]

                                MobilePages ->
                                    [ div [ Attr.class "space-y-3" ]
                                        (List.map (viewMobilePagesSection config model.mobileOpen currentSlug) grouped)
                                    ]
                            )
                        ]
                    ]
                ]


viewMobileSlidingTabs : Bool -> Int -> ( String, msg ) -> ( String, msg ) -> Html msg
viewMobileSlidingTabs isInteractive activeIdx ( firstLabel, firstMsg ) ( secondLabel, secondMsg ) =
    let
        tabBtn idx label clickMsg =
            button
                ([ Attr.type_ "button"
                 , Attr.attribute "role" "tab"
                 , Attr.attribute "aria-selected"
                    (if activeIdx == idx then
                        "true"

                     else
                        "false"
                    )
                 , Events.onClick clickMsg
                 , Attr.class
                    ("relative z-10 py-1 font-mono text-[10.5px] cursor-pointer transition-colors duration-150 "
                        ++ (if activeIdx == idx then
                                "text-[var(--page-fg)] font-medium"

                            else
                                "text-[var(--page-subtle)] hover:text-[var(--page-muted)]"
                           )
                        ++ " "
                        ++ focusRing
                    )
                 ]
                    ++ (if isInteractive then
                            []

                        else
                            [ Attr.tabindex -1 ]
                       )
                )
                [ text label ]
    in
    div
        [ Attr.attribute "role" "tablist"
        , Attr.attribute "aria-label" "Documentation sections"
        , Attr.class "relative inline-grid grid-cols-2 w-44 p-0.5 box-squircle bg-[var(--surface-2)]"
        ]
        [ div
            [ Attr.class "pointer-events-none absolute top-0.5 bottom-0.5 left-0.5 w-[calc((100%-4px)/2)] box-squircle bg-[var(--tab-bg)] transition-transform duration-200 ease-out"
            , Attr.style "transform" ("translate3d(" ++ String.fromInt (activeIdx * 100) ++ "%, 0, 0)")
            ]
            []
        , tabBtn 0 firstLabel firstMsg
        , tabBtn 1 secondLabel secondMsg
        ]


viewMobilePagesSection : ViewConfig msg -> Bool -> String -> ( String, List DocPage ) -> Html msg
viewMobilePagesSection config isOverlayOpen currentSlug ( sectionName, pages ) =
    div [ Attr.class "space-y-1" ]
        [ div [ Attr.class "font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--page-subtle)]/80 px-1.5" ]
            [ text sectionName ]
        , div [ Attr.class "grid grid-cols-1 sm:grid-cols-2 gap-1" ]
            (List.map (viewMobilePageLink config isOverlayOpen currentSlug) pages)
        ]


viewMobilePageLink : ViewConfig msg -> Bool -> String -> DocPage -> Html msg
viewMobilePageLink config isOverlayOpen currentSlug doc =
    let
        isCurrent =
            doc.slug == currentSlug
    in
    a
        ([ Attr.href (docHref doc.slug)
         , onInternalLinkClick (config.onOpenDoc doc.slug)
         , Attr.attribute "aria-current"
            (if isCurrent then
                "page"

             else
                "false"
            )
         , Attr.class
            ("flex items-center gap-x-2 px-2 py-1.5 btn-squircle text-[12px] transition-colors duration-150 "
                ++ (if isCurrent then
                        "bg-[var(--surface-2)] text-[var(--page-fg)] font-medium"

                    else
                        "text-[var(--page-subtle)] hover:text-[var(--page-fg)] hover:bg-[var(--surface-2)]/50"
                   )
                ++ " "
                ++ focusRing
            )
         ]
            ++ (if isOverlayOpen then
                    []

                else
                    [ Attr.tabindex -1 ]
               )
        )
        [ span [ Attr.class "min-w-0 flex-1 truncate" ] [ text doc.title ]
        , span [ Attr.class "shrink-0 font-mono text-[10px] text-[var(--page-subtle)]/75 tabular-nums" ]
            [ text (padTwo doc.order) ]
        ]


tocRailPixel : Bool -> Bool -> Html msg
tocRailPixel isActive isSub =
    if isActive then
        svg
            [ SvgAttr.viewBox "0 0 8 8"
            , SvgAttr.class "size-2 text-[var(--page-fg)] transition-transform duration-200 scale-100"
            , Attr.attribute "shape-rendering" "crispEdges"
            , Attr.attribute "aria-hidden" "true"
            ]
            [ rect [ SvgAttr.x "2", SvgAttr.y "0", SvgAttr.width "4", SvgAttr.height "2", SvgAttr.fill "currentColor" ] []
            , rect [ SvgAttr.x "0", SvgAttr.y "2", SvgAttr.width "8", SvgAttr.height "4", SvgAttr.fill "currentColor" ] []
            , rect [ SvgAttr.x "2", SvgAttr.y "6", SvgAttr.width "4", SvgAttr.height "2", SvgAttr.fill "currentColor" ] []
            ]

    else if isSub then
        svg
            [ SvgAttr.viewBox "0 0 8 8"
            , SvgAttr.class "size-2 text-[var(--page-subtle)]/45 group-hover/toc:text-[var(--page-fg)] transition-colors duration-150"
            , Attr.attribute "shape-rendering" "crispEdges"
            , Attr.attribute "aria-hidden" "true"
            ]
            [ rect [ SvgAttr.x "3", SvgAttr.y "3", SvgAttr.width "2", SvgAttr.height "2", SvgAttr.fill "currentColor" ] [] ]

    else
        svg
            [ SvgAttr.viewBox "0 0 8 8"
            , SvgAttr.class "size-2 text-[var(--page-subtle)]/70 group-hover/toc:text-[var(--page-fg)] transition-colors duration-150"
            , Attr.attribute "shape-rendering" "crispEdges"
            , Attr.attribute "aria-hidden" "true"
            ]
            [ rect [ SvgAttr.x "2", SvgAttr.y "2", SvgAttr.width "4", SvgAttr.height "4", SvgAttr.fill "currentColor" ] [] ]


chevronLeftIcon : Html msg
chevronLeftIcon =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "size-3.5 shrink-0 transition-transform duration-200 ease-out group-hover:-translate-x-0.5"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ path
            [ SvgAttr.d "M9.75 3.75L5.5 8L9.75 12.25"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            ]
            []
        ]


chevronRightIcon : Html msg
chevronRightIcon =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class "size-3.5 shrink-0 transition-transform duration-200 ease-out group-hover:translate-x-0.5"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ path
            [ SvgAttr.d "M6.25 3.75L10.5 8L6.25 12.25"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            ]
            []
        ]


chevronDownIcon : Bool -> Html msg
chevronDownIcon isOpen =
    svg
        [ SvgAttr.viewBox "0 0 16 16"
        , SvgAttr.fill "none"
        , SvgAttr.class
            ("size-3.5 shrink-0 transition-transform duration-200 ease-out "
                ++ (if isOpen then
                        "rotate-180"

                    else
                        "rotate-0"
                   )
            )
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ path
            [ SvgAttr.d "M3.75 6.25L8 10.5L12.25 6.25"
            , SvgAttr.stroke "currentColor"
            , SvgAttr.strokeWidth "1.5"
            , SvgAttr.strokeLinecap "round"
            , SvgAttr.strokeLinejoin "round"
            ]
            []
        ]

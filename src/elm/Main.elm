port module Main exposing (main)

import Browser
import Browser.Events
import Browser.Navigation as Nav
import Data.HeadingId as HeadingId exposing (HeadingId)
import Data.Route as Route exposing (Route(..))
import Data.Slug as Slug exposing (Slug)
import Data.Theme as Theme exposing (Theme(..))
import Effects.BayerMask as BayerMask
import Effects.DitherFooter as DitherFooter
import Effects.DitherTop as DitherTop
import Effects.GrainientBg as GrainientBg
import Effects.TocWingMorph as TocWingMorph
import Features.Blog as Blog
import Features.Components as Components
import Features.GithubGraph as GithubGraph
import Features.HomeContact as HomeContact
import Features.NotFound as NotFound
import Features.OgImages as OgImages
import Features.Twig as Twig
import Features.WorkSection as WorkSection
import Html exposing (Html, a, button, div, footer, h1, h2, main_, p, section, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Html.Lazy as Lazy
import Json.Decode as Decode exposing (Decoder)
import Process
import Svg exposing (path, rect, svg)
import Svg.Attributes as SvgAttr
import Task
import Time
import UI.Controls as Controls
import Url exposing (Url)


port copyToClipboard : String -> Cmd msg


port clipboardResult : (Bool -> msg) -> Sub msg


port reducedMotionChanged : (Bool -> msg) -> Sub msg


port setTheme : String -> Cmd msg


port syncMeta :
    { title : String
    , description : String
    , canonical : String
    , ogType : String
    , ogImage : String
    , ogImageAlt : String
    , favicon : String
    }
    -> Cmd msg


port resetScroll : () -> Cmd msg


port scrollToHeading : String -> Cmd msg


port activeHeadingChanged : (String -> msg) -> Sub msg


port footerVisibilityChanged : (Bool -> msg) -> Sub msg


port homeSectionChanged : (String -> msg) -> Sub msg


type alias Flags =
    { currentYear : String
    , diveDepthMeters : String
    , prefersReducedMotion : Bool
    , blogPosts : List Blog.Post
    , components : List Components.ComponentEntry
    , twigDocs : List Twig.DocPage
    }


type alias Model =
    { navKey : Nav.Key
    , flags : Flags
    , route : Route
    , pendingRoute : Maybe Route
    , lastPostSlug : Maybe Slug
    , lastTwigDocSlug : String
    , theme : Theme
    , motionPlaying : Bool
    , bayerMask : BayerMask.Model
    , tocWing : TocWingMorph.Model
    , twigWing : TocWingMorph.Model
    , escapeWing : TocWingMorph.Model
    , prWing : TocWingMorph.Model
    , prWingOpen : Bool
    , ditherTop : DitherTop.Model
    , ditherFooter : DitherFooter.Model
    , ditherAccumMs : Float
    , footerVisible : Bool
    , blog : Blog.Model
    , components : Components.Model
    , twig : Twig.Model
    , notFound : NotFound.Model
    , ogImages : OgImages.Model
    , openWorkId : Maybe String
    , hoveredWork : Maybe WorkSection.HoverRect
    , hoveredWorkStack : Maybe String
    , pinnedWorkStack : Maybe String
    , githubGraph : GithubGraph.Model
    , copyState : HomeContact.CopyState
    , copyTarget : Maybe HomeContact.CopyTarget
    , hoveredContact : Maybe HomeContact.HoverPill
    , hoveredControl : Maybe Controls.HoverPill
    , homeActiveSection : String
    , liveAnnouncement : String
    }


type Msg
    = TopDitherMsg DitherTop.Msg
    | FooterDitherMsg DitherFooter.Msg
    | BlogMsg Blog.Msg
    | ComponentsMsg Components.Msg
    | TwigMsg Twig.Msg
    | NotFoundMsg NotFound.Msg
    | OgImagesMsg OgImages.Msg
    | ToggleWorkDrawer String
    | HoverWorkDrawer (Maybe WorkSection.HoverRect)
    | HoverWorkStack (Maybe String)
    | ToggleWorkStack String
    | HoverContactCard (Maybe HomeContact.HoverPill)
    | HoverControl (Maybe Controls.HoverPill)
    | HomeSectionChanged String
    | ScrollToHomeSection String
    | JumpToGoWork
    | PulseAvatar
    | GithubGraphMsg GithubGraph.Msg
    | TogglePrWing
    | ClosePrWing
    | AnimationTick Float
    | ToggleTheme
    | ToggleMotion
    | ReducedMotionChanged Bool
    | Navigate Route
    | UrlRequested Browser.UrlRequest
    | UrlChanged Url
    | ActiveHeadingChanged String
    | FooterVisibilityChanged Bool
    | InitialHashJump HeadingId
    | CopyEmail
    | CopyDiscord
    | GotClipboardResult Bool
    | ResetCopyState
    | ResetCodeCopy
    | ResetComponentCopy
    | ResetHeadingCopy
    | ResetTwigCodeCopy
    | ResetTwigHeadingCopy


siteOrigin : String
siteOrigin =
    "https://samouly.dev"


emailAddress : String
emailAddress =
    "alasamouly@gmail.com"


discordUsername : String
discordUsername =
    "o6.r"


metaForRoute : Route -> Blog.Model -> Components.Model -> Twig.Model -> { title : String, description : String, canonical : String, ogType : String, ogImage : String, ogImageAlt : String, favicon : String }
metaForRoute route blogModel componentsModel twigModel =
    let
        path =
            Route.toPath route

        canonical =
            siteOrigin ++ path

        defaultDesc =
            "Alaa El-Samouly (Samouly, sam0uly) is an Egyptian software engineer at Charm building Go terminal interfaces, CLI tools (Twig, mural, Spin, bubbleMonitor, Mditor), NixOS setups, and web apps with Nuxt, Vue, and Elm."

        defaultFavicon =
            "/favicon.ico"

        twigFavicon =
            "/images/twig-logo.png"
    in
    case route of
        BlogIndex ->
            { title = "Writing | Alaa El-Samouly (Samouly)"
            , description = "Technical writing by Alaa El-Samouly (Samouly) on Go, Linux distributions, NixOS, terminal tooling, and software engineering."
            , canonical = canonical
            , ogType = "website"
            , ogImage = siteOrigin ++ "/og/blog.jpg"
            , ogImageAlt = "Writing by Alaa El-Samouly (Samouly) on Go, Linux, NixOS, and software engineering."
            , favicon = defaultFavicon
            }

        BlogPost slug ->
            case Blog.findBySlug slug blogModel of
                Just post ->
                    { title = post.title ++ " | Samouly"
                    , description =
                        if String.isEmpty post.summary then
                            defaultDesc

                        else
                            post.summary
                    , canonical = canonical
                    , ogType = "article"
                    , ogImage = siteOrigin ++ "/og/blog-" ++ Slug.toString post.slug ++ ".jpg"
                    , ogImageAlt = post.title ++ " by Alaa El-Samouly (Samouly)."
                    , favicon = defaultFavicon
                    }

                Nothing ->
                    { title = "Post not found | Samouly"
                    , description = defaultDesc
                    , canonical = canonical
                    , ogType = "website"
                    , ogImage = siteOrigin ++ "/og-image.jpg"
                    , ogImageAlt = "Portfolio of Alaa El-Samouly (Samouly), software engineer at Charm."
                    , favicon = defaultFavicon
                    }

        ComponentsIndex ->
            { title = "Components | Alaa El-Samouly (Samouly)"
            , description = "Interactive UI components built with Tailwind CSS, with copy-paste usage and source code for Vue, React, and Elm."
            , canonical = canonical
            , ogType = "website"
            , ogImage = siteOrigin ++ "/og-image.jpg"
            , ogImageAlt = "UI Components by Alaa El-Samouly (Samouly) for Vue, React, and Elm."
            , favicon = defaultFavicon
            }

        ComponentDetail slug ->
            case Components.findBySlug slug componentsModel of
                Just item ->
                    { title = item.title ++ " | Components · Samouly"
                    , description = item.summary
                    , canonical = canonical
                    , ogType = "article"
                    , ogImage = siteOrigin ++ "/og-image.jpg"
                    , ogImageAlt = item.title ++ " component for Vue, React, and Elm."
                    , favicon = defaultFavicon
                    }

                Nothing ->
                    { title = "Component not found | Samouly"
                    , description = defaultDesc
                    , canonical = canonical
                    , ogType = "website"
                    , ogImage = siteOrigin ++ "/og-image.jpg"
                    , ogImageAlt = "Component not found."
                    , favicon = defaultFavicon
                    }

        TwigLanding ->
            { title = "twig | Live Terminal Diff Viewer · Samouly"
            , description = "A live terminal diff viewer for working trees bigger than your screen. Watches while you edit, pages million-line diffs, and stages line-by-line in a single static Go binary."
            , canonical = canonical
            , ogType = "website"
            , ogImage = siteOrigin ++ "/og/twig.jpg"
            , ogImageAlt = "twig, a live terminal diff viewer written in Go by Alaa El-Samouly."
            , favicon = twigFavicon
            }

        TwigDocs maybeSlug ->
            let
                docSlug =
                    twigDocSlug maybeSlug
            in
            case Twig.findBySlug docSlug twigModel of
                Just doc ->
                    { title = doc.title ++ " | twig docs · Samouly"
                    , description =
                        if String.isEmpty doc.description then
                            doc.lead

                        else
                            doc.description
                    , canonical = canonical
                    , ogType = "article"
                    , ogImage = siteOrigin ++ "/og/twig.jpg"
                    , ogImageAlt = doc.title ++ " — twig documentation."
                    , favicon = twigFavicon
                    }

                Nothing ->
                    { title = "twig docs | Samouly"
                    , description = "Documentation for twig, a live terminal diff viewer written in Go."
                    , canonical = canonical
                    , ogType = "website"
                    , ogImage = siteOrigin ++ "/og/twig.jpg"
                    , ogImageAlt = "twig documentation by Alaa El-Samouly."
                    , favicon = twigFavicon
                    }

        NotFound _ ->
            { title = "404 Not Found | Samouly"
            , description = "Requested route was not found on samouly.dev."
            , canonical = canonical
            , ogType = "website"
            , ogImage = siteOrigin ++ "/og-image.jpg"
            , ogImageAlt = "404 Not Found on Samouly portfolio."
            , favicon = defaultFavicon
            }

        _ ->
            { title = "Alaa El-Samouly (Samouly) | Software Engineer at Charm"
            , description = defaultDesc
            , canonical = canonical
            , ogType = "website"
            , ogImage = siteOrigin ++ "/og-image.jpg"
            , ogImageAlt = "Portfolio of Alaa El-Samouly (Samouly), software engineer at Charm, featuring Bayer dither artwork and selected Go, Linux, and web projects."
            , favicon = defaultFavicon
            }


defaultFlags : Flags
defaultFlags =
    { currentYear = "2026"
    , diveDepthMeters = "35"
    , prefersReducedMotion = False
    , blogPosts = []
    , components = []
    , twigDocs = []
    }


decodeFlags : Decoder Flags
decodeFlags =
    Decode.map6 Flags
        (Decode.field "currentYear" Decode.string)
        (Decode.field "diveDepthMeters" Decode.string)
        (Decode.field "prefersReducedMotion" Decode.bool)
        (Decode.oneOf
            [ Decode.field "blogPosts" Blog.decodePosts
            , Decode.succeed []
            ]
        )
        (Decode.oneOf
            [ Decode.field "components" Components.decodeList
            , Decode.succeed []
            ]
        )
        (Decode.oneOf
            [ Decode.field "twigDocs" Twig.decodeDocs
            , Decode.succeed []
            ]
        )


main : Program Decode.Value Model Msg
main =
    Browser.application
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        , onUrlRequest = UrlRequested
        , onUrlChange = UrlChanged
        }


init : Decode.Value -> Url -> Nav.Key -> ( Model, Cmd Msg )
init rawFlags url navKey =
    let
        decodedFlags =
            Decode.decodeValue decodeFlags rawFlags |> Result.withDefault defaultFlags

        ( topModel, topCmd ) =
            DitherTop.init decodedFlags.prefersReducedMotion

        ( githubModel, githubCmd ) =
            GithubGraph.init

        initialRoute =
            Route.fromPath url.path

        initialSlug =
            case initialRoute of
                BlogPost slug ->
                    Just slug

                _ ->
                    Nothing

        blogModel =
            Blog.init decodedFlags.blogPosts

        hashJumpCmd =
            url.fragment
                |> Maybe.andThen HeadingId.fromString
                |> Maybe.map (\hid -> Process.sleep 80 |> Task.perform (\_ -> InitialHashJump hid))
                |> Maybe.withDefault Cmd.none
        componentsModel =
            Components.init decodedFlags.prefersReducedMotion decodedFlags.components

        twigModel =
            Twig.init decodedFlags.twigDocs

        initialTwigSlug =
            case initialRoute of
                TwigDocs maybeSlug ->
                    twigDocSlug maybeSlug

                _ ->
                    ""

        initialRouteCmd =
            case initialRoute of
                BlogPost slug ->
                    Cmd.map BlogMsg (Blog.ensureLoaded slug blogModel)

                ComponentDetail slug ->
                    Cmd.map ComponentsMsg (Components.ensureLoaded slug componentsModel)

                TwigDocs maybeSlug ->
                    Cmd.map TwigMsg (Twig.ensureLoaded (twigDocSlug maybeSlug) twigModel)

                _ ->
                    Cmd.none
    in
    ( { navKey = navKey
      , flags = decodedFlags
      , route = initialRoute
      , pendingRoute = Nothing
      , lastPostSlug = initialSlug
      , lastTwigDocSlug = initialTwigSlug
      , theme = Dark
      , motionPlaying = not decodedFlags.prefersReducedMotion
      , bayerMask = BayerMask.init decodedFlags.prefersReducedMotion
      , tocWing =
            TocWingMorph.init
                decodedFlags.prefersReducedMotion
                (case initialRoute of
                    BlogPost _ ->
                        True

                    _ ->
                        False
                )
      , twigWing = TocWingMorph.init decodedFlags.prefersReducedMotion (isTwigDocsRoute initialRoute)
      , escapeWing = TocWingMorph.init decodedFlags.prefersReducedMotion (isNotFoundRoute initialRoute)
      , prWing = TocWingMorph.init decodedFlags.prefersReducedMotion False
      , prWingOpen = False
      , ditherTop = topModel
      , ditherFooter = DitherFooter.init decodedFlags.prefersReducedMotion
      , ditherAccumMs = 0
      , footerVisible = True
      , blog = blogModel
      , components = componentsModel
      , twig = twigModel
      , notFound = NotFound.init
      , ogImages = OgImages.init decodedFlags.blogPosts
      , openWorkId = Nothing
      , hoveredWork = Nothing
      , hoveredWorkStack = Nothing
      , pinnedWorkStack = Nothing
      , githubGraph = githubModel
      , copyState = HomeContact.CopyIdle
      , copyTarget = Nothing
      , hoveredContact = Nothing
      , hoveredControl = Nothing
      , homeActiveSection = "about"
      , liveAnnouncement = ""
      }
    , Cmd.batch
        [ Cmd.map TopDitherMsg topCmd
        , Cmd.map GithubGraphMsg githubCmd
        , initialRouteCmd
        , syncMeta (metaForRoute initialRoute blogModel componentsModel twigModel)
        , hashJumpCmd
        ]
    )


subscriptions : Model -> Sub Msg
subscriptions model =
    let
        onHome =
            model.route == Home

        onDitherComponent =
            case model.route of
                ComponentsIndex ->
                    True

                ComponentDetail slug ->
                    Slug.toString slug == "dither-footer"

                _ ->
                    False

        needsHighFps =
            BayerMask.isAnimating model.bayerMask
                || TocWingMorph.isAnimating model.tocWing
                || TocWingMorph.isAnimating model.twigWing
                || TocWingMorph.isAnimating model.escapeWing
                || TocWingMorph.isAnimating model.prWing
                || (onHome && DitherTop.isAnimating model.ditherTop)
                || (model.footerVisible && DitherFooter.isAnimating model.ditherFooter)
                || (onDitherComponent && Components.isPreviewFooterAnimating model.components)
                || (isNotFoundRoute model.route && NotFound.isAnimating model.notFound)

        needsAmbientFooter =
            (model.footerVisible || isNotFoundRoute model.route) && model.motionPlaying && not model.flags.prefersReducedMotion
    in
    Sub.batch
        [ clipboardResult GotClipboardResult
        , reducedMotionChanged ReducedMotionChanged
        , activeHeadingChanged ActiveHeadingChanged
        , footerVisibilityChanged FooterVisibilityChanged
        , homeSectionChanged HomeSectionChanged
        , if needsHighFps then
            Browser.Events.onAnimationFrameDelta AnimationTick

          else if needsAmbientFooter then
            Time.every 50 (\_ -> AnimationTick 50)

          else
            Sub.none
        ]


isNotFoundRoute : Route -> Bool
isNotFoundRoute route =
    case route of
        NotFound _ ->
            True

        _ ->
            False


isTwigDocsRoute : Route -> Bool
isTwigDocsRoute route =
    case route of
        TwigDocs _ ->
            True

        _ ->
            False


twigDocSlug : Maybe Slug -> String
twigDocSlug maybeSlug =
    maybeSlug
        |> Maybe.map Slug.toString
        |> Maybe.withDefault ""


themeToString : Theme -> String
themeToString theme =
    case theme of
        Dark ->
            "dark"

        Light ->
            "light"


stepHoverPill : Bool -> Maybe { a | visible : Bool, animate : Bool } -> Maybe { a | visible : Bool, animate : Bool } -> Maybe { a | visible : Bool, animate : Bool }
stepHoverPill prefersReducedMotion maybeNext current =
    let
        wasVisible =
            Maybe.map .visible current == Just True
    in
    case maybeNext of
        Just r ->
            if r.visible then
                Just { r | animate = wasVisible && not prefersReducedMotion }

            else
                Maybe.map (\prev -> { prev | visible = False, animate = False }) current

        Nothing ->
            Maybe.map (\prev -> { prev | visible = False, animate = False }) current


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        TopDitherMsg subMsg ->
            ( { model | ditherTop = DitherTop.update subMsg model.ditherTop }
            , Cmd.none
            )

        FooterDitherMsg subMsg ->
            ( { model | ditherFooter = DitherFooter.update subMsg model.ditherFooter }
            , Cmd.none
            )

        BlogMsg subMsg ->
            let
                ( nextBlog, effect ) =
                    Blog.update subMsg model.blog

                copyHeadingCmd =
                    case effect.copyHeading of
                        Just hid ->
                            let
                                fullPath =
                                    Route.toPath model.route ++ "#" ++ HeadingId.toString hid
                            in
                            Cmd.batch
                                [ Nav.replaceUrl model.navKey fullPath
                                , copyToClipboard (siteOrigin ++ fullPath)
                                , Process.sleep 1800 |> Task.perform (\_ -> ResetHeadingCopy)
                                ]

                        Nothing ->
                            Cmd.none

                cmds =
                    copyHeadingCmd
                        :: List.filterMap identity
                            [ Maybe.map (HeadingId.toString >> scrollToHeading) effect.scrollTo
                            , Maybe.map copyToClipboard effect.copyText
                            , Maybe.map (\_ -> Process.sleep 1800 |> Task.perform (\_ -> ResetCodeCopy)) effect.copyText
                            ]
            in
            ( { model | blog = nextBlog }
            , Cmd.batch cmds
            )

        ResetCodeCopy ->
            ( { model | blog = Blog.clearCopiedCode model.blog }
            , Cmd.none
            )

        ResetComponentCopy ->
            ( { model | components = Components.clearCopied model.components }
            , Cmd.none
            )

        ResetHeadingCopy ->
            ( { model | blog = Blog.clearCopiedHeading model.blog }
            , Cmd.none
            )

        TwigMsg subMsg ->
            let
                ( nextTwig, effect ) =
                    Twig.update subMsg model.twig

                copyHeadingCmd =
                    case effect.copyHeading of
                        Just hid ->
                            let
                                fullPath =
                                    Route.toPath model.route ++ "#" ++ HeadingId.toString hid
                            in
                            Cmd.batch
                                [ Nav.replaceUrl model.navKey fullPath
                                , copyToClipboard (siteOrigin ++ fullPath)
                                , Process.sleep 1800 |> Task.perform (\_ -> ResetTwigHeadingCopy)
                                ]

                        Nothing ->
                            Cmd.none

                cmds =
                    copyHeadingCmd
                        :: List.filterMap identity
                            [ Maybe.map (HeadingId.toString >> scrollToHeading) effect.scrollTo
                            , Maybe.map copyToClipboard effect.copyText
                            , Maybe.map (\_ -> Process.sleep 1800 |> Task.perform (\_ -> ResetTwigCodeCopy)) effect.copyText
                            ]
            in
            ( { model | twig = nextTwig }
            , Cmd.batch cmds
            )

        ResetTwigCodeCopy ->
            ( { model | twig = Twig.clearCopiedCode model.twig }
            , Cmd.none
            )

        ResetTwigHeadingCopy ->
            ( { model | twig = Twig.clearCopiedHeading model.twig }
            , Cmd.none
            )

        NotFoundMsg subMsg ->
            ( { model | notFound = NotFound.update subMsg model.notFound }
            , Cmd.none
            )

        ComponentsMsg subMsg ->
            let
                ( nextComponents, maybeCopy ) =
                    Components.update subMsg model.components

                copyCmd =
                    case maybeCopy of
                        Just snippet ->
                            Cmd.batch
                                [ copyToClipboard snippet
                                , Process.sleep 1800 |> Task.perform (\_ -> ResetComponentCopy)
                                ]

                        Nothing ->
                            Cmd.none
            in
            ( { model | components = nextComponents }
            , copyCmd
            )

        OgImagesMsg subMsg ->
            ( { model | ogImages = OgImages.update subMsg model.ogImages }
            , Cmd.none
            )

        ToggleWorkDrawer projectId ->
            let
                nextOpen =
                    if model.openWorkId == Just projectId then
                        Nothing

                    else
                        Just projectId
            in
            ( { model
                | openWorkId = nextOpen
                , hoveredWork = Maybe.map (\r -> { r | visible = False, animate = False }) model.hoveredWork
              }
            , Cmd.none
            )

        HoverWorkDrawer maybeNext ->
            ( { model | hoveredWork = stepHoverPill model.flags.prefersReducedMotion maybeNext model.hoveredWork }
            , Cmd.none
            )

        HoverWorkStack maybeStack ->
            ( { model | hoveredWorkStack = maybeStack }
            , Cmd.none
            )

        ToggleWorkStack stackName ->
            let
                nextPinned =
                    if model.pinnedWorkStack == Just stackName then
                        Nothing

                    else
                        Just stackName
            in
            ( { model | pinnedWorkStack = nextPinned }
            , Cmd.none
            )

        HoverContactCard maybeNext ->
            ( { model | hoveredContact = stepHoverPill model.flags.prefersReducedMotion maybeNext model.hoveredContact }
            , Cmd.none
            )

        HoverControl maybeNext ->
            ( { model | hoveredControl = stepHoverPill model.flags.prefersReducedMotion maybeNext model.hoveredControl }
            , Cmd.none
            )

        HomeSectionChanged sectionId ->
            if sectionId == model.homeActiveSection then
                ( model, Cmd.none )

            else
                ( { model | homeActiveSection = sectionId }
                , Cmd.none
                )

        ScrollToHomeSection sectionId ->
            ( model, scrollToHeading sectionId )

        JumpToGoWork ->
            ( { model | pinnedWorkStack = Just "Go" }
            , scrollToHeading "work"
            )

        PulseAvatar ->
            ( { model | ditherTop = DitherTop.triggerRipple model.ditherTop }
            , Cmd.none
            )

        GithubGraphMsg subMsg ->
            let
                ( nextGraph, graphCmd ) =
                    GithubGraph.update subMsg model.githubGraph
            in
            ( { model | githubGraph = nextGraph }
            , Cmd.map GithubGraphMsg graphCmd
            )

        TogglePrWing ->
            let
                nextOpen =
                    not model.prWingOpen
            in
            ( { model
                | prWingOpen = nextOpen
                , prWing = TocWingMorph.setOpen model.flags.prefersReducedMotion nextOpen model.prWing
              }
            , Cmd.none
            )

        ClosePrWing ->
            ( { model
                | prWingOpen = False
                , prWing = TocWingMorph.setOpen model.flags.prefersReducedMotion False model.prWing
              }
            , Cmd.none
            )

        ActiveHeadingChanged rawId ->
            case HeadingId.fromString rawId of
                Just hid ->
                    ( { model
                        | blog = Blog.setActiveHeading hid model.blog
                        , twig = Twig.setActiveHeading hid model.twig
                      }
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )

        FooterVisibilityChanged isVisible ->
            ( { model | footerVisible = isVisible }, Cmd.none )

        InitialHashJump hid ->
            ( model, scrollToHeading (HeadingId.toString hid) )

        UrlRequested urlRequest ->
            case urlRequest of
                Browser.Internal url ->
                    if url.path == Route.toPath model.route && url.fragment /= Nothing then
                        ( model, Cmd.none )

                    else
                        startNavigation True (Route.fromPath url.path) model

                Browser.External href ->
                    ( model, Nav.load href )

        UrlChanged url ->
            startNavigation False (Route.fromPath url.path) model

        AnimationTick dtMs ->
            let
                ( nextMask, maskEvent ) =
                    BayerMask.tick dtMs model.bayerMask

                ( ( nextTheme, nextRoute, nextPending ), maskCmd ) =
                    case maskEvent of
                        BayerMask.SwapTheme target ->
                            ( ( target, model.route, model.pendingRoute )
                            , setTheme (themeToString target)
                            )

                        BayerMask.SwapRoute ->
                            ( ( model.theme, Maybe.withDefault model.route model.pendingRoute, Nothing )
                            , resetScroll ()
                            )

                        BayerMask.NoEvent ->
                            ( ( model.theme, model.route, model.pendingRoute )
                            , Cmd.none
                            )

                nextLastSlug =
                    case nextRoute of
                        BlogPost slug ->
                            Just slug

                        _ ->
                            model.lastPostSlug

                nextLastTwigSlug =
                    case nextRoute of
                        TwigDocs maybeSlug ->
                            twigDocSlug maybeSlug

                        _ ->
                            model.lastTwigDocSlug

                shouldWingOpen =
                    case ( nextRoute, nextPending ) of
                        ( BlogPost _, Just Home ) ->
                            False

                        ( BlogPost _, Just BlogIndex ) ->
                            False

                        ( BlogPost _, _ ) ->
                            True

                        ( _, Just (BlogPost _) ) ->
                            True

                        _ ->
                            False

                nextTocWing =
                    model.tocWing
                        |> TocWingMorph.setOpen model.flags.prefersReducedMotion shouldWingOpen
                        |> TocWingMorph.tick dtMs

                shouldTwigWingOpen =
                    case ( nextRoute, nextPending ) of
                        ( r, Nothing ) ->
                            isTwigDocsRoute r

                        ( _, Just pending ) ->
                            isTwigDocsRoute pending

                nextTwigWing =
                    model.twigWing
                        |> TocWingMorph.setOpen model.flags.prefersReducedMotion shouldTwigWingOpen
                        |> TocWingMorph.tick dtMs

                shouldEscapeOpen =
                    case ( nextRoute, nextPending ) of
                        ( r, Nothing ) ->
                            isNotFoundRoute r

                        ( _, Just pending ) ->
                            isNotFoundRoute pending

                nextEscapeWing =
                    model.escapeWing
                        |> TocWingMorph.setOpen model.flags.prefersReducedMotion shouldEscapeOpen
                        |> TocWingMorph.tick dtMs

                routeSupportsPrWing r =
                    case r of
                        Home ->
                            True

                        ComponentDetail s ->
                            Slug.toString s == "github-contribution-graph"

                        _ ->
                            False

                shouldPrOpen =
                    model.prWingOpen && routeSupportsPrWing nextRoute && nextPending == Nothing

                nextPrWing =
                    model.prWing
                        |> TocWingMorph.setOpen model.flags.prefersReducedMotion shouldPrOpen
                        |> TocWingMorph.tick dtMs

                ditherTopActive =
                    model.route == Home && DitherTop.isAnimating model.ditherTop

                ditherFooterInteractive =
                    model.footerVisible && DitherFooter.isAnimating model.ditherFooter

                ( shouldTickFooter, footerDt, nextDitherAccum ) =
                    if ditherFooterInteractive then
                        ( True, dtMs, 0 )

                    else if model.footerVisible && model.motionPlaying then
                        let
                            accum =
                                model.ditherAccumMs + dtMs
                        in
                        if accum >= 45.0 then
                            ( True, accum, 0 )

                        else
                            ( False, 0, accum )

                    else
                        ( False, 0, 0 )
                tickCmd =
                    maskCmd
            in
            ( { model
                | theme = nextTheme
                , route = nextRoute
                , pendingRoute = nextPending
                , lastPostSlug = nextLastSlug
                , lastTwigDocSlug = nextLastTwigSlug
                , bayerMask = nextMask
                , tocWing = nextTocWing
                , twigWing = nextTwigWing
                , escapeWing = nextEscapeWing
                , prWing = nextPrWing
                , prWingOpen = shouldPrOpen
                , ditherAccumMs = nextDitherAccum
                , ditherTop =
                    if ditherTopActive then
                        DitherTop.tick model.motionPlaying dtMs model.ditherTop

                    else
                        model.ditherTop
                , ditherFooter =
                    if shouldTickFooter then
                        DitherFooter.tick model.motionPlaying footerDt model.ditherFooter

                    else
                        model.ditherFooter
                , components =
                    case model.route of
                        ComponentsIndex ->
                            Components.tickPreviewFooter dtMs model.components

                        ComponentDetail slug ->
                            if Slug.toString slug == "dither-footer" then
                                Components.tickPreviewFooter dtMs model.components

                            else
                                model.components

                        _ ->
                            model.components
                , notFound =
                    if isNotFoundRoute model.route then
                        NotFound.tick model.motionPlaying dtMs model.notFound

                    else
                        model.notFound
              }
            , tickCmd
            )

        Navigate target ->
            startNavigation True target model

        ToggleTheme ->
            let
                targetTheme =
                    Theme.toggle model.theme

                announcement =
                    case targetTheme of
                        Light ->
                            "Switched to light theme."

                        Dark ->
                            "Switched to dark theme."

                ( nextMask, immediateSwap ) =
                    BayerMask.startThemeSwitch model.flags.prefersReducedMotion model.theme targetTheme model.bayerMask
            in
            case immediateSwap of
                Just swapped ->
                    ( { model
                        | theme = swapped
                        , bayerMask = nextMask
                        , liveAnnouncement = announcement
                      }
                    , setTheme (themeToString swapped)
                    )

                Nothing ->
                    ( { model
                        | bayerMask = nextMask
                        , liveAnnouncement = announcement
                      }
                    , Cmd.none
                    )

        ToggleMotion ->
            let
                nextPlaying =
                    not model.motionPlaying
            in
            ( { model
                | motionPlaying = nextPlaying
                , liveAnnouncement =
                    if nextPlaying then
                        "Motion resumed."

                    else
                        "Motion paused."
              }
            , Cmd.none
            )

        ReducedMotionChanged prefersReduced ->
            let
                currentFlags =
                    model.flags
            in
            ( { model
                | flags = { currentFlags | prefersReducedMotion = prefersReduced }
                , motionPlaying = not prefersReduced
              }
            , Cmd.none
            )

        CopyEmail ->
            ( { model
                | copyState = HomeContact.CopyIdle
                , copyTarget = Just HomeContact.CopyTargetEmail
                , liveAnnouncement = "Copying email…"
              }
            , copyToClipboard emailAddress
            )

        CopyDiscord ->
            ( { model
                | copyState = HomeContact.CopyIdle
                , copyTarget = Just HomeContact.CopyTargetDiscord
                , liveAnnouncement = "Copying Discord username…"
              }
            , copyToClipboard discordUsername
            )

        GotClipboardResult succeeded ->
            if succeeded then
                let
                    announcement =
                        case model.copyTarget of
                            Just HomeContact.CopyTargetDiscord ->
                                "Discord username copied to clipboard."

                            _ ->
                                "Email copied to clipboard."
                in
                ( { model
                    | copyState = HomeContact.CopySucceeded
                    , liveAnnouncement = announcement
                  }
                , Process.sleep 2200 |> Task.perform (\_ -> ResetCopyState)
                )

            else
                let
                    announcement =
                        case model.copyTarget of
                            Just HomeContact.CopyTargetDiscord ->
                                "Clipboard unavailable. Discord username is o6.r."

                            _ ->
                                "Clipboard unavailable. Open the email link directly."
                in
                ( { model
                    | copyState = HomeContact.CopyFailed
                    , liveAnnouncement = announcement
                  }
                , Process.sleep 2800 |> Task.perform (\_ -> ResetCopyState)
                )

        ResetCopyState ->
            ( { model | copyState = HomeContact.CopyIdle, copyTarget = Nothing }, Cmd.none )


startNavigation : Bool -> Route -> Model -> ( Model, Cmd Msg )
startNavigation shouldPush target model =
    let
        alreadyThere =
            model.route == target && model.pendingRoute == Nothing

        alreadyHeadingThere =
            model.pendingRoute == Just target
    in
    if alreadyThere || alreadyHeadingThere then
        ( model, Cmd.none )

    else
        let
            announcement =
                case target of
                    Home ->
                        "Navigated to portfolio."

                    BlogIndex ->
                        "Navigated to blog."

                    BlogPost _ ->
                        "Opened blog post."

                    ComponentsIndex ->
                        "Opened components library."

                    ComponentDetail _ ->
                        "Opened component details."

                    OgImagesRoute ->
                        "Opened Open Graph gallery."

                    TwigLanding ->
                        "Opened twig project overview."

                    TwigDocs _ ->
                        "Opened twig documentation."

                    NotFound _ ->
                        "404. Page not found."

            pushCmd =
                if shouldPush then
                    Nav.pushUrl model.navKey (Route.toPath target)

                else
                    Cmd.none

            metaCmd =
                syncMeta (metaForRoute target model.blog model.components model.twig)

            loadRouteCmd =
                case target of
                    BlogPost slug ->
                        Cmd.map BlogMsg (Blog.ensureLoaded slug model.blog)

                    ComponentDetail slug ->
                        Cmd.map ComponentsMsg (Components.ensureLoaded slug model.components)

                    TwigDocs maybeSlug ->
                        Cmd.map TwigMsg (Twig.ensureLoaded (twigDocSlug maybeSlug) model.twig)

                    _ ->
                        Cmd.none

            ( nextMask, immediate ) =
                BayerMask.startRouteSwitch model.flags.prefersReducedMotion model.bayerMask

            targetIsPost =
                case target of
                    BlogPost _ ->
                        True

                    _ ->
                        False

            nextWing =
                TocWingMorph.setOpen model.flags.prefersReducedMotion targetIsPost model.tocWing

            nextTwigWing =
                TocWingMorph.setOpen model.flags.prefersReducedMotion (isTwigDocsRoute target) model.twigWing

            nextEscapeWing =
                TocWingMorph.setOpen model.flags.prefersReducedMotion (isNotFoundRoute target) model.escapeWing

            nextPrOpen =
                model.prWingOpen
                    && (case target of
                            Home ->
                                True

                            ComponentDetail s ->
                                Slug.toString s == "github-contribution-graph"

                            _ ->
                                False
                       )

            nextPrWing =
                TocWingMorph.setOpen model.flags.prefersReducedMotion nextPrOpen model.prWing
        in
        if immediate then
            ( { model
                | route = target
                , pendingRoute = Nothing
                , lastPostSlug =
                    case target of
                        BlogPost slug ->
                            Just slug

                        _ ->
                            model.lastPostSlug
                , lastTwigDocSlug =
                    case target of
                        TwigDocs maybeSlug ->
                            twigDocSlug maybeSlug

                        _ ->
                            model.lastTwigDocSlug
                , bayerMask = nextMask
                , tocWing = nextWing
                , twigWing = nextTwigWing
                , escapeWing = nextEscapeWing
                , prWing = nextPrWing
                , prWingOpen = nextPrOpen
                , hoveredControl = Nothing
                , hoveredWork = Nothing
                , hoveredContact = Nothing
                , liveAnnouncement = announcement
              }
            , Cmd.batch [ pushCmd, metaCmd, loadRouteCmd, resetScroll () ]
            )

        else
            ( { model
                | pendingRoute = Just target
                , bayerMask = nextMask
                , tocWing = nextWing
                , twigWing = nextTwigWing
                , escapeWing = nextEscapeWing
                , prWing = nextPrWing
                , prWingOpen = nextPrOpen
                , hoveredControl = Nothing
                , hoveredWork = Nothing
                , hoveredContact = Nothing
                , liveAnnouncement = announcement
              }
            , Cmd.batch [ pushCmd, metaCmd, loadRouteCmd ]
            )


focusRing : String
focusRing =
    "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[var(--page-fg)] focus-visible:ring-offset-4 focus-visible:ring-offset-[var(--page-bg)]"


makeBlogConfig : Theme -> Bool -> Maybe Controls.HoverPill -> String -> { toMsg : Blog.Msg -> Msg, onBackHome : Msg, onOpenBlogIndex : Msg, onOpenPost : Slug -> Msg, onToggleTheme : Msg, onToggleMotion : Msg, theme : Theme, motionPlaying : Bool, hoveredControl : Maybe Controls.HoverPill, onHoverControl : Maybe Controls.HoverPill -> Msg, currentYear : String }
makeBlogConfig theme motionPlaying hoveredControl currentYear =
    { toMsg = BlogMsg
    , onBackHome = Navigate Home
    , onOpenBlogIndex = Navigate BlogIndex
    , onOpenPost = \slug -> Navigate (BlogPost slug)
    , onToggleTheme = ToggleTheme
    , onToggleMotion = ToggleMotion
    , theme = theme
    , motionPlaying = motionPlaying
    , hoveredControl = hoveredControl
    , onHoverControl = HoverControl
    , currentYear = currentYear
    }


viewBlogIndexLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> Blog.Model -> Html Msg
viewBlogIndexLazy theme motionPlaying hoveredControl currentYear blog =
    Blog.viewIndex (makeBlogConfig theme motionPlaying hoveredControl currentYear) blog


viewBlogPostLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> Blog.Model -> Slug -> Html Msg
viewBlogPostLazy theme motionPlaying hoveredControl currentYear blog slug =
    Blog.viewPost (makeBlogConfig theme motionPlaying hoveredControl currentYear) blog slug


viewOgImagesLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> List Blog.Post -> OgImages.Model -> Html Msg
viewOgImagesLazy theme motionPlaying hoveredControl currentYear posts ogModel =
    OgImages.view
        { toMsg = OgImagesMsg
        , onBackHome = Navigate Home
        , onOpenBlogIndex = Navigate BlogIndex
        , onToggleTheme = ToggleTheme
        , onToggleMotion = ToggleMotion
        , theme = theme
        , motionPlaying = motionPlaying
        , hoveredControl = hoveredControl
        , onHoverControl = HoverControl
        , currentYear = currentYear
        , posts = posts
        }
        ogModel


makeComponentsConfig : Theme -> Bool -> Maybe Controls.HoverPill -> String -> GithubGraph.Model -> Bool -> Float -> Components.ViewConfig Msg
makeComponentsConfig theme motionPlaying hoveredControl currentYear githubGraph prOpen prCoverage =
    { toMsg = ComponentsMsg
    , onBackHome = Navigate Home
    , onOpenComponentsIndex = Navigate ComponentsIndex
    , onOpenComponent = \slug -> Navigate (ComponentDetail slug)
    , onOpenBlogIndex = Navigate BlogIndex
    , onToggleTheme = ToggleTheme
    , onToggleMotion = ToggleMotion
    , onGithubGraphMsg = GithubGraphMsg
    , onTogglePrWing = TogglePrWing
    , githubGraph = githubGraph
    , prOpen = prOpen
    , prCoverage = prCoverage
    , theme = theme
    , motionPlaying = motionPlaying
    , hoveredControl = hoveredControl
    , onHoverControl = HoverControl
    , currentYear = currentYear
    }


viewComponentsIndexLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> GithubGraph.Model -> Components.Model -> Html Msg
viewComponentsIndexLazy theme motionPlaying hoveredControl currentYear githubGraph compModel =
    Components.viewIndex (makeComponentsConfig theme motionPlaying hoveredControl currentYear githubGraph False 0) compModel


viewComponentDetailLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> GithubGraph.Model -> Bool -> Float -> Components.Model -> Slug -> Html Msg
viewComponentDetailLazy theme motionPlaying hoveredControl currentYear githubGraph prOpen prCoverage compModel slug =
    Components.viewDetail (makeComponentsConfig theme motionPlaying hoveredControl currentYear githubGraph prOpen prCoverage) compModel slug


viewDesktopTocWingLazy : Bool -> Float -> Theme -> BayerMask.Model -> Blog.Model -> Maybe Slug -> Html Msg
viewDesktopTocWingLazy wingMoving morphProgress theme bayerMask blog wingSlug =
    Blog.viewDesktopTocWing
        (makeBlogConfig theme True Nothing "")
        morphProgress
        (BayerMask.sheetTintColorStyle theme bayerMask)
        (if wingMoving then
            text ""

         else
            Lazy.lazy2 BayerMask.viewOverlay theme bayerMask
        )
        blog
        wingSlug


viewMobileTocOverlayLazy : Theme -> BayerMask.Model -> Blog.Model -> Slug -> Html Msg
viewMobileTocOverlayLazy theme bayerMask blog slug =
    Blog.viewMobileTocOverlay
        (makeBlogConfig theme True Nothing "")
        (BayerMask.sheetTintColorStyle theme bayerMask)
        blog
        slug


makeTwigConfig : Theme -> Bool -> Maybe Controls.HoverPill -> String -> Twig.ViewConfig Msg
makeTwigConfig theme motionPlaying hoveredControl currentYear =
    { toMsg = TwigMsg
    , onBackHome = Navigate Home
    , onOpenTwigLanding = Navigate TwigLanding
    , onOpenDoc =
        \rawSlug ->
            if String.isEmpty rawSlug then
                Navigate (TwigDocs Nothing)

            else
                Navigate (TwigDocs (Slug.fromString rawSlug))
    , onToggleTheme = ToggleTheme
    , onToggleMotion = ToggleMotion
    , theme = theme
    , motionPlaying = motionPlaying
    , hoveredControl = hoveredControl
    , onHoverControl = HoverControl
    , currentYear = currentYear
    }


viewTwigLandingLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> Twig.Model -> Html Msg
viewTwigLandingLazy theme motionPlaying hoveredControl currentYear twigModel =
    Twig.viewLanding (makeTwigConfig theme motionPlaying hoveredControl currentYear) twigModel


viewTwigDocLazy : Theme -> Bool -> Maybe Controls.HoverPill -> String -> Twig.Model -> String -> Html Msg
viewTwigDocLazy theme motionPlaying hoveredControl currentYear twigModel docSlug =
    Twig.viewDocPage (makeTwigConfig theme motionPlaying hoveredControl currentYear) twigModel docSlug


viewDesktopTwigWingLazy : Bool -> Float -> Theme -> BayerMask.Model -> Twig.Model -> String -> Html Msg
viewDesktopTwigWingLazy wingMoving morphProgress theme bayerMask twigModel docSlug =
    Twig.viewDesktopDocsWing
        (makeTwigConfig theme True Nothing "")
        morphProgress
        (BayerMask.sheetTintColorStyle theme bayerMask)
        (if wingMoving then
            text ""

         else
            Lazy.lazy2 BayerMask.viewOverlay theme bayerMask
        )
        twigModel
        docSlug


viewMobileTwigOverlayLazy : Theme -> BayerMask.Model -> Twig.Model -> String -> Html Msg
viewMobileTwigOverlayLazy theme bayerMask twigModel docSlug =
    Twig.viewMobileDocsOverlay
        (makeTwigConfig theme True Nothing "")
        (BayerMask.sheetTintColorStyle theme bayerMask)
        twigModel
        docSlug


viewDesktopPrWingLazy : Bool -> Float -> Theme -> BayerMask.Model -> GithubGraph.Model -> Html Msg
viewDesktopPrWingLazy wingMoving morphProgress theme bayerMask graphModel =
    GithubGraph.viewDesktopPrWing
        { toMsg = GithubGraphMsg
        , onClose = ClosePrWing
        }
        morphProgress
        (BayerMask.sheetTintColorStyle theme bayerMask)
        (if wingMoving then
            text ""

         else
            Lazy.lazy2 BayerMask.viewOverlay theme bayerMask
        )
        graphModel


makeNotFoundConfig : Theme -> Bool -> Maybe Controls.HoverPill -> String -> NotFound.ViewConfig Msg
makeNotFoundConfig theme motionPlaying hoveredControl currentYear =
    { toMsg = NotFoundMsg
    , onNavigate = Navigate
    , onToggleTheme = ToggleTheme
    , onToggleMotion = ToggleMotion
    , theme = theme
    , motionPlaying = motionPlaying
    , hoveredControl = hoveredControl
    , onHoverControl = HoverControl
    , currentYear = currentYear
    }


viewDesktopEscapeWingLazy : Bool -> Float -> Theme -> Bool -> Maybe Controls.HoverPill -> BayerMask.Model -> Html Msg
viewDesktopEscapeWingLazy wingMoving morphProgress theme motionPlaying hoveredControl bayerMask =
    NotFound.viewDesktopEscapeWing
        (makeNotFoundConfig theme motionPlaying hoveredControl "")
        morphProgress
        (BayerMask.sheetTintColorStyle theme bayerMask)
        (if wingMoving then
            text ""

         else
            Lazy.lazy2 BayerMask.viewOverlay theme bayerMask
        )


viewMobilePrOverlayLazy : Bool -> Theme -> BayerMask.Model -> GithubGraph.Model -> Html Msg
viewMobilePrOverlayLazy isOpen theme bayerMask graphModel =
    GithubGraph.viewMobilePrOverlay
        { toMsg = GithubGraphMsg
        , onClose = ClosePrWing
        }
        isOpen
        (BayerMask.sheetTintColorStyle theme bayerMask)
        graphModel


viewEdgeBlurTop : Theme -> BayerMask.Model -> Html Msg
viewEdgeBlurTop theme bayerMask =
    div
        ([ Attr.id "sheet-blur-top"
         , Attr.attribute "aria-hidden" "true"
         , Attr.class "pointer-events-none select-none absolute inset-x-0 top-0 h-16 sm:h-20 z-20 sheet-squircle-shape pblur sheet-edge-blur"
         ]
            ++ BayerMask.sheetTintColorStyle theme bayerMask
        )
        [ Html.node "i" [] [], Html.node "i" [] [] ]


viewEdgeBlurBottom : Theme -> BayerMask.Model -> Html Msg
viewEdgeBlurBottom theme bayerMask =
    div
        ([ Attr.id "sheet-blur-bottom"
         , Attr.attribute "aria-hidden" "true"
         , Attr.class "pointer-events-none select-none absolute inset-x-0 bottom-0 h-20 z-20 pblur pblur-bottom sheet-edge-blur-bottom"
         ]
            ++ BayerMask.sheetTintColorStyle theme bayerMask
        )
        [ Html.node "i" [] [], Html.node "i" [] [] ]


view : Model -> Browser.Document Msg
view model =
    { title =
        case model.route of
            Home ->
                "Alaa El-Samouly (Samouly) | Software Engineer at Charm"

            BlogIndex ->
                "Writing | Alaa El-Samouly (Samouly)"

            BlogPost slug ->
                case Blog.findBySlug slug model.blog of
                    Just post ->
                        post.title ++ " | Samouly"

                    Nothing ->
                        "Post not found | Samouly"

            ComponentsIndex ->
                "Components | Alaa El-Samouly (Samouly)"

            ComponentDetail slug ->
                case Components.findBySlug slug model.components of
                    Just item ->
                        item.title ++ " | Components · Samouly"

                    Nothing ->
                        "Component not found | Samouly"

            OgImagesRoute ->
                "Open Graph Studio | Samouly"

            TwigLanding ->
                "twig | Live Terminal Diff Viewer · Samouly"

            TwigDocs maybeSlug ->
                case Twig.findBySlug (twigDocSlug maybeSlug) model.twig of
                    Just doc ->
                        doc.title ++ " | twig docs · Samouly"

                    Nothing ->
                        "twig docs | Samouly"

            NotFound _ ->
                "404 Not Found | Samouly"
    , body =
        viewSheetBody model
    }


viewSheetBody : Model -> List (Html Msg)
viewSheetBody model =
        [ div
            [ Attr.class "fixed inset-0 h-dvh bg-transparent text-[var(--page-fg)] flex flex-col items-center overflow-hidden px-3 sm:px-6 select-none" ]
            [ Lazy.lazy2 GrainientBg.view model.theme model.motionPlaying
            , a
                [ Attr.href "#main-content"
                , Attr.class
                    ("sr-only focus:not-sr-only focus:fixed focus:top-4 focus:left-4 focus:z-50 focus:inline-flex focus:items-center focus:min-h-11 focus:px-4 focus:rounded-sm focus:bg-[var(--page-fg)] focus:text-[var(--page-bg)] focus:text-sm focus:font-medium "
                        ++ focusRing
                    )
                ]
                [ text "Skip to Content" ]
            , div
                [ Attr.class "relative z-10 mt-14 sm:mt-16 w-full max-w-[50rem] flex-1 min-h-0 flex flex-col" ]
                [ div
                    ([ Attr.attribute "aria-hidden" "true"
                     , Attr.class "pointer-events-none absolute inset-0 z-0 sheet-squircle shadow-[var(--sheet-outer-shadow)]"
                     ]
                        ++ BayerMask.sheetDropShadowStyle model.bayerMask
                    )
                    []
                , let
                    wingSlug =
                        case ( model.route, model.pendingRoute ) of
                            ( BlogPost slug, _ ) ->
                                Just slug

                            ( _, Just (BlogPost slug) ) ->
                                Just slug

                            _ ->
                                model.lastPostSlug
                  in
                  Lazy.lazy6 viewDesktopTocWingLazy (TocWingMorph.isAnimating model.tocWing) (TocWingMorph.progress model.tocWing) model.theme model.bayerMask model.blog wingSlug
                , let
                    twigWingSlug =
                        case ( model.route, model.pendingRoute ) of
                            ( TwigDocs maybeSlug, _ ) ->
                                twigDocSlug maybeSlug

                            ( _, Just (TwigDocs maybeSlug) ) ->
                                twigDocSlug maybeSlug

                            _ ->
                                model.lastTwigDocSlug
                  in
                  Lazy.lazy6 viewDesktopTwigWingLazy (TocWingMorph.isAnimating model.twigWing) (TocWingMorph.progress model.twigWing) model.theme model.bayerMask model.twig twigWingSlug
                , Lazy.lazy6 viewDesktopEscapeWingLazy (TocWingMorph.isAnimating model.escapeWing) (TocWingMorph.progress model.escapeWing) model.theme model.motionPlaying model.hoveredControl model.bayerMask
                , Lazy.lazy5 viewDesktopPrWingLazy (TocWingMorph.isAnimating model.prWing) (TocWingMorph.progress model.prWing) model.theme model.bayerMask model.githubGraph
                , div
                    ([ Attr.id "content-sheet"
                     , Attr.attribute "data-grainient-shield" "true"
                     , Attr.class "sheet-squircle select-text relative z-10 w-full flex-1 min-h-0 flex flex-col bg-[var(--page-bg)] shadow-[var(--sheet-inset)]"
                     ]
                        ++ BayerMask.sheetBackgroundStyle model.theme model.bayerMask
                    )
                    [ div
                        [ Attr.id "dither-stage"
                        , Attr.class "scroll-clean relative z-0 flex-1 min-h-0 rounded-t-[2.4rem] overflow-x-hidden overflow-y-auto flex flex-col justify-between"
                        ]
                        [ main_
                            [ Attr.id "main-content"
                            , Attr.tabindex -1
                            , Attr.class ("relative z-20 pointer-events-none w-full pl-5 pr-7 sm:px-10 pt-5 sm:pt-7 pb-3 flex-1 flex flex-col justify-start " ++ focusRing)
                            ]
                            [ case model.route of
                                Home ->
                                    let
                                        ( prBtnDisplayOpen, prBtnCoverage ) =
                                            prBtnDitherState model.prWing

                                        activeWorkStack =
                                            case model.hoveredWorkStack of
                                                Just s ->
                                                    Just s

                                                Nothing ->
                                                    model.pinnedWorkStack
                                    in
                                    div
                                        [ Attr.attribute "data-home-root" "true"
                                        , Attr.class "flex flex-col pointer-events-auto"
                                        ]
                                        [ Lazy.lazy6 viewAbout (model.homeActiveSection == "about") model.flags.diveDepthMeters model.theme model.motionPlaying model.ditherTop model.hoveredControl
                                        , Lazy.lazy5 viewWork (model.homeActiveSection == "work") model.openWorkId model.hoveredWork activeWorkStack model.pinnedWorkStack
                                        , Lazy.lazy5 viewGithub (model.homeActiveSection == "github" || model.prWingOpen) model.theme prBtnDisplayOpen prBtnCoverage model.githubGraph
                                        , Lazy.lazy4 viewContact (model.homeActiveSection == "contact") model.copyState model.copyTarget model.hoveredContact
                                        ]

                                BlogIndex ->
                                    Lazy.lazy5 viewBlogIndexLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.blog

                                BlogPost slug ->
                                    Lazy.lazy6 viewBlogPostLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.blog slug

                                ComponentsIndex ->
                                    Lazy.lazy6 viewComponentsIndexLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.githubGraph model.components

                                ComponentDetail slug ->
                                    let
                                        ( prBtnDisplayOpen, prBtnCoverage ) =
                                            prBtnDitherState model.prWing
                                    in
                                    viewComponentDetailLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.githubGraph prBtnDisplayOpen prBtnCoverage model.components slug

                                OgImagesRoute ->
                                    Lazy.lazy6 viewOgImagesLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.blog.posts model.ogImages

                                TwigLanding ->
                                    Lazy.lazy5 viewTwigLandingLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.twig

                                TwigDocs maybeSlug ->
                                    Lazy.lazy6 viewTwigDocLazy model.theme model.motionPlaying model.hoveredControl model.flags.currentYear model.twig (twigDocSlug maybeSlug)

                                NotFound requestedPath ->
                                    NotFound.view
                                        (makeNotFoundConfig model.theme model.motionPlaying model.hoveredControl model.flags.currentYear)
                                        requestedPath
                                        model.notFound
                            ]
                        , Lazy.lazy2 viewFooter model.theme model.ditherFooter
                        ]
                    , case model.route of
                        BlogPost slug ->
                            Lazy.lazy4 viewMobileTocOverlayLazy model.theme model.bayerMask model.blog slug

                        TwigDocs maybeSlug ->
                            Lazy.lazy4 viewMobileTwigOverlayLazy model.theme model.bayerMask model.twig (twigDocSlug maybeSlug)

                        Home ->
                            Lazy.lazy4 viewMobilePrOverlayLazy model.prWingOpen model.theme model.bayerMask model.githubGraph

                        ComponentDetail slug ->
                            if Slug.toString slug == "github-contribution-graph" then
                                Lazy.lazy4 viewMobilePrOverlayLazy model.prWingOpen model.theme model.bayerMask model.githubGraph

                            else
                                text ""

                        _ ->
                            text ""
                    , Lazy.lazy2 viewEdgeBlurTop model.theme model.bayerMask
                    , Lazy.lazy2 viewEdgeBlurBottom model.theme model.bayerMask
                    , Lazy.lazy2 BayerMask.viewOverlay model.theme model.bayerMask
                    , Lazy.lazy viewScrollTrack ()
                    ]
                ]
            , div
                [ Attr.attribute "aria-live" "polite"
                , Attr.attribute "aria-atomic" "true"
                , Attr.class "sr-only"
                ]
                [ text model.liveAnnouncement ]
            ]
        ]


viewScrollTrack : () -> Html Msg
viewScrollTrack _ =
    div
        [ Attr.id "mobile-scroll-track"
        , Attr.attribute "aria-hidden" "true"
        , Attr.style "opacity" "0"
        , Attr.style "pointer-events" "none"
        , Attr.class "cursor-pointer touch-none select-none absolute right-2 top-11 bottom-0 z-30 w-[12px] rounded-t-full rounded-b-none pt-[3px] px-[3px] pb-0 grainient-scroll-track before:content-[''] before:absolute before:-inset-x-3 before:inset-y-0"
        ]
        [ div
            [ Attr.id "mobile-scroll-thumb"
            , Attr.class "w-full rounded-full grainient-scroll-thumb pointer-events-none"
            ]
            []
        ]



-- VERTICAL ROTATED SECTION HEADING WITH SOLID-BOTTOM TO TOP-DITHER CAP


viewVerticalTabBox : Bool -> String -> String -> String -> Html Msg -> Html Msg
viewVerticalTabBox isActive activeBg activeFg sectionId innerLabel =
    let
        bgColor =
            if isActive then
                activeBg

            else
                "var(--tab-bg)"
    in
    div [ Attr.class "flex flex-col items-start shrink-0" ]
        [ div
            [ Attr.class "bayer-tab-trigger inline-flex sm:flex-col items-stretch h-5 sm:h-auto sm:w-7 transition-[color,transform] duration-250 cursor-pointer"
            , Attr.style "color" bgColor
            , Events.onClick (ScrollToHomeSection sectionId)
            , Attr.attribute "data-active"
                (if isActive then
                    "true"

                 else
                    "false"
                )
            ]
            [ div [ Attr.class "hidden sm:block" ] [ ditherCapSvg ]
            , innerLabel
            , div [ Attr.class "sm:hidden flex items-stretch" ] [ ditherTailSvg ]
            ]
        ]


viewVerticalLabel : Bool -> String -> String -> String -> Html Msg
viewVerticalLabel isActive activeBg activeFg labelText =
    let
        ( bgColor, fgColor ) =
            if isActive then
                ( activeBg, activeFg )

            else
                ( "var(--tab-bg)", "var(--tab-fg)" )

        sectionId =
            String.toLower labelText
    in
    viewVerticalTabBox isActive
        activeBg
        activeFg
        sectionId
        (button
            [ Attr.type_ "button"
            , Attr.title ("Jump to " ++ labelText)
            , Attr.class ("font-mono text-[10px] tracking-[0.14em] px-2 sm:px-0 sm:py-2.5 flex items-center justify-center leading-none transition-colors duration-250 cursor-pointer " ++ focusRing)
            , Attr.style "background-color" bgColor
            , Attr.style "color" fgColor
            ]
            [ span [ Attr.class "sm:vertical-heading" ] [ text labelText ] ]
        )


viewVerticalHeading : Bool -> String -> String -> String -> String -> Html Msg
viewVerticalHeading isActive activeBg activeFg headingId labelText =
    let
        ( bgColor, fgColor ) =
            if isActive then
                ( activeBg, activeFg )

            else
                ( "var(--tab-bg)", "var(--tab-fg)" )

        sectionId =
            String.toLower labelText
    in
    viewVerticalTabBox isActive
        activeBg
        activeFg
        sectionId
        (h2
            [ Attr.id headingId
            , Attr.class "font-mono text-[10px] tracking-[0.14em] flex items-stretch justify-center leading-none transition-colors duration-250"
            , Attr.style "background-color" bgColor
            , Attr.style "color" fgColor
            ]
            [ button
                [ Attr.type_ "button"
                , Attr.title ("Jump to " ++ labelText)
                , Attr.class ("w-full px-2 sm:px-0 sm:py-2.5 flex items-center justify-center cursor-pointer " ++ focusRing)
                ]
                [ span [ Attr.class "sm:vertical-heading" ] [ text labelText ] ]
            ]
        )


bayerRankAttr : Int -> Int -> Html.Attribute msg
bayerRankAttr x y =
    let
        b2 ax ay =
            let
                fx =
                    toFloat (modBy 2 ax)

                fy =
                    toFloat (modBy 2 ay)
            in
            (fx * 0.5 + fy * fy * 0.75) - toFloat (floor (fx * 0.5 + fy * fy * 0.75))

        rank =
            round ((b2 (x // 2) (y // 2) * 0.25 + b2 x y) * 6.0)
    in
    Attr.style "--bayer-r" (String.fromInt (clamp 0 7 rank))


ditherTailSvg : Html msg
ditherTailSvg =
    let
        px x y w h =
            rect
                [ SvgAttr.x (String.fromInt x)
                , SvgAttr.y (String.fromInt y)
                , SvgAttr.width (String.fromInt w)
                , SvgAttr.height (String.fromInt h)
                , SvgAttr.fill "currentColor"
                , bayerRankAttr x y
                ]
                []
    in
    svg
        [ SvgAttr.viewBox "0 0 6 6"
        , SvgAttr.preserveAspectRatio "none"
        , SvgAttr.class "bayer-tab-cap block w-4 h-full -ml-px shrink-0"
        , Attr.attribute "shape-rendering" "crispEdges"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ px 0 0 1 6
        , px 1 0 1 2
        , px 1 3 1 2
        , px 2 1 1 1
        , px 2 3 1 1
        , px 2 5 1 1
        , px 3 0 1 1
        , px 3 2 1 1
        , px 3 4 1 1
        , px 4 1 1 1
        , px 4 5 1 1
        , px 5 3 1 1
        ]


ditherCapSvg : Html msg
ditherCapSvg =
    let
        px x y w h =
            rect
                [ SvgAttr.x (String.fromInt x)
                , SvgAttr.y (String.fromInt y)
                , SvgAttr.width (String.fromInt w)
                , SvgAttr.height (String.fromInt h)
                , SvgAttr.fill "currentColor"
                , bayerRankAttr x y
                ]
                []
    in
    svg
        [ SvgAttr.viewBox "0 0 12 8"
        , SvgAttr.preserveAspectRatio "none"
        , SvgAttr.class "bayer-tab-cap block w-full h-3.5 -mb-px"
        , Attr.attribute "shape-rendering" "crispEdges"
        , Attr.attribute "aria-hidden" "true"
        , Attr.attribute "focusable" "false"
        ]
        [ px 1 0 1 1
        , px 5 0 1 1
        , px 9 0 1 1
        , px 3 1 1 1
        , px 7 1 1 1
        , px 11 1 1 1
        , px 0 2 1 1
        , px 2 2 1 1
        , px 4 2 1 1
        , px 6 2 1 1
        , px 8 2 1 1
        , px 10 2 1 1
        , px 1 3 1 1
        , px 3 3 1 1
        , px 5 3 1 1
        , px 7 3 1 1
        , px 9 3 1 1
        , px 11 3 1 1
        , px 0 4 1 1
        , px 2 4 1 1
        , px 4 4 1 1
        , px 6 4 1 1
        , px 8 4 1 1
        , px 10 4 1 1
        , px 0 5 2 1
        , px 3 5 3 1
        , px 7 5 3 1
        , px 11 5 1 1
        , px 0 6 4 1
        , px 5 6 4 1
        , px 10 6 2 1
        , px 0 7 12 1
        ]



-- 1. ABOUT


viewAbout : Bool -> String -> Theme -> Bool -> DitherTop.Model -> Maybe Controls.HoverPill -> Html Msg
viewAbout isActive diveDepthMeters theme motionPlaying ditherTopModel hoveredControl =
    section
        [ Attr.id "about"
        , Attr.attribute "data-home-section" "about"
        , Attr.attribute "aria-labelledby" "about-heading"
        , Attr.class "scroll-mt-8 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ Lazy.lazy4 viewVerticalLabel isActive "var(--callout-note-bg)" "var(--callout-note-fg)" "About"
        , div [ Attr.class "min-w-0 grid grid-cols-[1fr_auto] sm:grid-rows-[auto_auto_1fr] gap-x-4 sm:gap-x-5 items-start" ]
            [ Lazy.lazy viewAboutHeader ()
            , div [ Attr.class "col-start-2 row-start-1 row-span-2 sm:justify-self-center shrink-0" ]
                [ Lazy.lazy2 DitherTop.view theme ditherTopModel |> Html.map TopDitherMsg ]
            , div [ Attr.class "col-start-1 row-start-2 mt-2 sm:col-start-2 sm:row-start-3 sm:mt-2 sm:justify-self-center" ]
                [ Controls.viewHomeBar
                    { theme = theme
                    , motionPlaying = motionPlaying
                    , hoveredPill = hoveredControl
                    , onHover = HoverControl
                    , onToggleTheme = ToggleTheme
                    , onToggleMotion = ToggleMotion
                    }
                    { blogHref = "/blog"
                    , onOpenBlog = Navigate BlogIndex
                    }
                ]
            , Lazy.lazy viewAboutBio diveDepthMeters
            ]
        ]


viewAboutHeader : () -> Html Msg
viewAboutHeader _ =
    div [ Attr.class "col-start-1 row-start-1 flex flex-col sm:flex-row sm:flex-wrap sm:items-baseline gap-x-3 gap-y-0.5 min-w-0 sm:pt-1" ]
        [ h1
            [ Attr.id "about-heading"
            , Attr.attribute "translate" "no"
            , Events.onClick PulseAvatar
            , Attr.title "Ripple portrait"
            , Attr.class "font-display font-semibold text-2xl sm:text-[2.125rem] leading-[1.08] tracking-[-0.03em] text-balance text-[var(--page-fg)] cursor-pointer select-none"
            ]
            [ text "Alaa\u{00A0}El-Samouly" ]
        , p [ Attr.class "font-mono text-xs text-[var(--page-subtle)]" ]
            [ span [ Attr.attribute "translate" "no", Attr.class "about-handle" ] [ text "sam0uly" ]
            , text " · Egypt"
            ]
        ]


viewDiveOdometer : String -> Html msg
viewDiveOdometer diveDepthMeters =
    let
        renderChar ch =
            case String.toInt (String.fromChar ch) of
                Just n ->
                    span
                        [ Attr.class "dive-digit-window"
                        , Attr.style "--d" (String.fromInt n)
                        ]
                        [ span [ Attr.class "dive-digit-reel", Attr.attribute "aria-hidden" "true" ]
                            (List.map
                                (\i -> span [ Attr.class "dive-digit-cell" ] [ text (String.fromInt i) ])
                                (List.range 0 n)
                            )
                        , span [ Attr.class "sr-only" ] [ text (String.fromInt n) ]
                        ]

                Nothing ->
                    span [] [ text (String.fromChar ch) ]
    in
    span
        [ Attr.class "dive-odometer tabular-nums text-[var(--page-fg)]"
        , Attr.title "35 meters freediving"
        ]
        (List.map renderChar (String.toList diveDepthMeters)
            ++ [ span [] [ text "\u{00A0}m" ] ]
        )


viewAboutBio : String -> Html Msg
viewAboutBio diveDepthMeters =
    p [ Attr.class "col-span-2 row-start-3 sm:col-span-1 sm:col-start-1 sm:row-start-2 sm:row-span-2 mt-3 sm:mt-2.5 text-[14.5px] sm:text-[15px] leading-[1.62] text-pretty text-[var(--page-muted)]" ]
        [ text "Software engineer at "
        , a
            [ Attr.href "https://charm.land"
            , Attr.target "_blank"
            , Attr.rel "noopener noreferrer"
            , Attr.attribute "translate" "no"
            , Attr.class
                ("about-charm-link text-[var(--page-fg)] font-medium rounded-xs "
                    ++ focusRing
                )
            ]
            [ text "Charm" ]
        , text ", building terminal interfaces and CLI tooling in "
        , button
            [ Attr.type_ "button"
            , Attr.attribute "translate" "no"
            , Events.onMouseEnter (HoverWorkStack (Just "Go"))
            , Events.onMouseLeave (HoverWorkStack Nothing)
            , Events.onClick JumpToGoWork
            , Attr.title "Spotlight Go projects"
            , Attr.class ("about-bio-go text-[var(--page-fg)] font-medium cursor-pointer rounded-xs " ++ focusRing)
            ]
            [ text "Go" ]
        , text ", plus web applications in "
        , span [ Attr.attribute "translate" "no", Attr.class "text-[var(--page-fg)] font-medium" ] [ text "Nuxt" ]
        , text " and "
        , span [ Attr.attribute "translate" "no", Attr.class "text-[var(--page-fg)] font-medium" ] [ text "Vue" ]
        , text ". Outside work: tennis, freediving to "
        , viewDiveOdometer diveDepthMeters
        , text ", bird hunting, and riding a "
        , span [ Attr.attribute "translate" "no", Attr.class "text-[var(--page-fg)]" ] [ text "Lifan\u{00A0}KPV150" ]
        , text "."
        ]



-- 2. WORK


viewWork : Bool -> Maybe String -> Maybe WorkSection.HoverRect -> Maybe String -> Maybe String -> Html Msg
viewWork isActive openWorkId hoveredWork activeStack pinnedStack =
    section
        [ Attr.id "work"
        , Attr.attribute "data-home-section" "work"
        , Attr.attribute "aria-labelledby" "work-heading"
        , Attr.class "scroll-mt-8 mt-14 sm:mt-24 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ viewVerticalHeading isActive "var(--callout-note-bg)" "var(--callout-note-fg)" "work-heading" "Work"
        , WorkSection.view
            { onToggle = ToggleWorkDrawer
            , onHover = HoverWorkDrawer
            , onNavigate = Navigate
            , onHoverStack = HoverWorkStack
            , onToggleStack = ToggleWorkStack
            }
            openWorkId
            hoveredWork
            activeStack
            pinnedStack
        ]



-- 3. GITHUB


prBtnDitherState : TocWingMorph.Model -> ( Bool, Float )
prBtnDitherState prWing =
    let
        p =
            clamp 0 1 (TocWingMorph.progress prWing)
    in
    if p < 0.5 then
        ( False, p * 2.0 )

    else
        ( True, (1.0 - p) * 2.0 )


viewGithub : Bool -> Theme -> Bool -> Float -> GithubGraph.Model -> Html Msg
viewGithub isActive theme prBtnDisplayOpen prBtnCoverage graphModel =
    section
        [ Attr.id "github"
        , Attr.attribute "data-home-section" "github"
        , Attr.attribute "aria-labelledby" "github-heading"
        , Attr.class "scroll-mt-8 mt-12 sm:mt-16 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ viewVerticalHeading isActive "var(--callout-tip-bg)" "var(--callout-tip-fg)" "github-heading" "GitHub"
        , GithubGraph.view
            { toMsg = GithubGraphMsg
            , onTogglePrWing = TogglePrWing
            , prWingOpen = prBtnDisplayOpen
            , prBtnCoverage = prBtnCoverage
            }
            theme
            graphModel
        ]



-- 4. CONTACT


viewContact : Bool -> HomeContact.CopyState -> Maybe HomeContact.CopyTarget -> Maybe HomeContact.HoverPill -> Html Msg
viewContact isActive copyState copyTarget hoveredPill =
    section
        [ Attr.id "contact"
        , Attr.attribute "data-home-section" "contact"
        , Attr.attribute "aria-labelledby" "contact-heading"
        , Attr.class "scroll-mt-8 mt-12 sm:mt-14 pb-4 sm:pb-6 flex flex-col gap-y-3 sm:grid sm:grid-cols-[2.75rem_1fr] sm:gap-x-6 sm:items-start"
        ]
        [ viewVerticalHeading isActive "var(--callout-warn-bg)" "var(--callout-warn-fg)" "contact-heading" "Contact"
        , HomeContact.view
            { copyState = copyState
            , copyTarget = copyTarget
            , hoveredPill = hoveredPill
            , onCopyEmail = CopyEmail
            , onCopyDiscord = CopyDiscord
            , onHoverCard = HoverContactCard
            }
        ]


viewFooter : Theme -> DitherFooter.Model -> Html Msg
viewFooter theme ditherFooterModel =
    footer [ Attr.id "dither-footer", Attr.class "relative z-10 w-full -mt-4 sm:-mt-20 pointer-events-none" ]
        [ div [ Attr.class "pointer-events-auto" ]
            [ DitherFooter.view theme ditherFooterModel |> Html.map FooterDitherMsg ]
        ]

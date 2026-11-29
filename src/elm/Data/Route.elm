module Data.Route exposing (Route(..), fromPath, toPath)

import Data.Slug as Slug exposing (Slug)


type Route
    = Home
    | BlogIndex
    | BlogPost Slug
    | ComponentsIndex
    | ComponentDetail Slug
    | TwigLanding
    | TwigDocs (Maybe Slug)
    | OgImagesRoute
    | NotFound String


fromPath : String -> Route
fromPath raw =
    let
        cleaned =
            raw
                |> String.trim
                |> (\s ->
                        if String.startsWith "/" s then
                            String.dropLeft 1 s

                        else
                            s
                   )
                |> (\s ->
                        if String.endsWith "/" s then
                            String.dropRight 1 s

                        else
                            s
                   )
    in
    if String.isEmpty cleaned then
        Home

    else if cleaned == "og-images" then
        OgImagesRoute

    else if cleaned == "blog" then
        BlogIndex

    else if String.startsWith "blog/" cleaned then
        case Slug.fromString (String.dropLeft 5 cleaned) of
            Just slug ->
                BlogPost slug

            Nothing ->
                BlogIndex

    else if cleaned == "components" then
        ComponentsIndex

    else if String.startsWith "components/" cleaned then
        case Slug.fromString (String.dropLeft 11 cleaned) of
            Just slug ->
                ComponentDetail slug

            Nothing ->
                ComponentsIndex

    else if cleaned == "twig" then
        TwigLanding

    else if cleaned == "twig/docs" then
        TwigDocs Nothing

    else if String.startsWith "twig/docs/" cleaned then
        case Slug.fromString (String.dropLeft 10 cleaned) of
            Just slug ->
                TwigDocs (Just slug)

            Nothing ->
                TwigDocs Nothing

    else
        NotFound ("/" ++ cleaned)


toPath : Route -> String
toPath route =
    case route of
        Home ->
            "/"

        BlogIndex ->
            "/blog"

        BlogPost slug ->
            "/blog/" ++ Slug.toString slug

        ComponentsIndex ->
            "/components"

        ComponentDetail slug ->
            "/components/" ++ Slug.toString slug

        TwigLanding ->
            "/twig"

        TwigDocs Nothing ->
            "/twig/docs"

        TwigDocs (Just slug) ->
            "/twig/docs/" ++ Slug.toString slug

        OgImagesRoute ->
            "/og-images"

        NotFound path ->
            if String.startsWith "/" path then
                path

            else
                "/" ++ path

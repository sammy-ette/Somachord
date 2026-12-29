import gleam/bool
import gleam/int
import gleam/json
import gleam/list
import gleam/option
import gleam/string
import lustre
import lustre/attribute
import lustre/component
import lustre/effect
import lustre/element
import lustre/element/html
import lustre/event
import rsvp
import somachord/api/api
import somachord/api/models as api_models
import somachord/components
import somachord/elements
import somachord/model
import somachord/msg
import somachord/pages/error
import somachord/storage
import varasto

const album_list_size = 24

type MixedItem {
  MixedItem(
    href: String,
    title: String,
    cover_art_id: String,
    play: model.PlayRequest,
  )
}

pub type AlbumList {
  AlbumList(type_: String, albums: List(api_models.Album))
}

pub type Model {
  Model(
    albumlists: List(AlbumList),
    playlists: List(api_models.Playlist),
    pending: Int,
    failed: Bool,
  )
}

pub type Msg {
  AlbumListRetrieved(
    Result(Result(api.AlbumList, api.SubsonicError), rsvp.Error),
  )
  PlaylistsRetrieved(
    Result(Result(List(api_models.Playlist), api.SubsonicError), rsvp.Error),
  )
  Play(model.PlayRequest)
  Retry
  ComponentClick
}

pub fn register() {
  lustre.register(
    lustre.component(init, update, view, [component.open_shadow_root(True)]),
    "home-page",
  )
}

pub fn element(attrs: List(attribute.Attribute(msg.Msg))) {
  element.element(
    "home-page",
    [
      case components.layout() {
        model.Desktop -> attribute.class("border border-[#131313]")
        model.Mobile -> attribute.none()
      },
      attribute.class(
        "flex-1 min-h-0 px-4 py-2 rounded-[10px] bg-[#060606] overflow-y-auto overflow-x-hidden [&::-webkit-scrollbar]:w-1 [&::-webkit-scrollbar-track]:rounded-full [&::-webkit-scrollbar-track]:bg-zinc-950 [&::-webkit-scrollbar-thumb]:rounded-full [&::-webkit-scrollbar-thumb]:bg-zinc-700",
      ),
      ..attrs
    ],
    [],
  )
}

fn new_model(pending: Int) {
  Model(albumlists: [], playlists: [], pending:, failed: False)
}

fn init(_) {
  case storage.create() |> varasto.get("auth") {
    Ok(_) -> #(new_model(5), fetch())
    Error(_) -> #(new_model(0), effect.none())
  }
}

fn fetch() {
  let assert Ok(stg) = storage.create() |> varasto.get("auth")
  effect.batch([
    api.album_list(stg.auth, "frequent", 0, album_list_size, AlbumListRetrieved),
    api.album_list(stg.auth, "recent", 0, album_list_size, AlbumListRetrieved),
    api.album_list(stg.auth, "newest", 0, album_list_size, AlbumListRetrieved),
    api.album_list(stg.auth, "random", 0, album_list_size, AlbumListRetrieved),
    api.playlists(stg.auth, PlaylistsRetrieved),
  ])
}

fn update(m: Model, msg: Msg) {
  let pending = int.max(m.pending - 1, 0)

  case msg {
    AlbumListRetrieved(Ok(Ok(api.AlbumList(type_, list)))) -> {
      #(
        Model(
          ..m,
          pending:,
          albumlists: [AlbumList(type_:, albums: list), ..m.albumlists]
            |> list.sort(fn(list1: AlbumList, list2: AlbumList) {
              let list_order = fn(type_: String) -> Int {
                case type_ {
                  "frequent" -> 4
                  "newest" -> 3
                  "random" -> 2
                  _ -> 1
                }
              }
              int.compare(list_order(list1.type_), list_order(list2.type_))
            }),
        ),
        effect.none(),
      )
    }
    AlbumListRetrieved(Ok(Error(e))) -> {
      echo "subsonic error"
      echo e
      #(Model(..m, pending:), effect.none())
    }
    AlbumListRetrieved(Error(e)) -> {
      echo "rsvp error"
      echo e
      #(Model(..m, pending:, failed: True), effect.none())
    }
    PlaylistsRetrieved(Ok(Ok(playlists))) -> #(
      Model(..m, pending:, playlists:),
      effect.none(),
    )
    PlaylistsRetrieved(Ok(Error(e))) -> {
      echo "subsonic error"
      echo e
      #(Model(..m, pending:), effect.none())
    }
    PlaylistsRetrieved(Error(e)) -> {
      echo "rsvp error"
      echo e
      #(Model(..m, pending:, failed: True), effect.none())
    }
    Retry -> #(new_model(5), fetch())
    Play(req) -> #(
      m,
      event.emit(
        "play",
        json.object([
          #("id", json.string(req.id)),
          #("type", json.string(req.type_)),
        ]),
      ),
    )
    _ -> #(m, effect.none())
  }
}

fn section_title(title: String) {
  html.h1([attribute.class("sticky ml-2 text-lg font-semibold")], [
    element.text(title),
  ])
}

fn view(m: Model) {
  use <- bool.lazy_guard(m.failed, fn() {
    error.page(error.NoConnection, event.on_click(Retry))
  })
  use <- bool.lazy_guard(m.pending > 0, fn() { element.none() })

  html.div(
    [
      components.redirect_click(ComponentClick),
      attribute.class("flex flex-col gap-6 overflow-y-auto pb-4"),
    ],
    [
      html.div([attribute.class("flex flex-col gap-3")], [
        html.div(
          [
            attribute.class(
              "grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4",
            ),
          ],
          list.map(mixed_items(m), mixed_card),
        ),
      ]),
      ..list.map(
        m.albumlists
          |> list.filter(fn(album_list) { album_list.type_ != "recent" })
          |> list.reverse,
        fn(album_list) {
          album_shelf(
            case album_list.type_ {
              "newest" -> "New Additions"
              "frequent" -> "Made For You"
              typ -> string.capitalise(typ)
            },
            album_list.albums,
          )
        },
      )
    ],
  )
}

fn album_shelf(title: String, albums: List(api_models.Album)) {
  case list.is_empty(albums) {
    True -> element.none()
    False ->
      html.div([attribute.class("flex flex-col gap-5")], [
        section_title(title),
        html.div(
          [
            attribute.class(
              "flex gap-3 overflow-auto px-3 pb-3 [scrollbar-width:none] [&::-webkit-scrollbar]:h-0",
            ),
          ],
          list.map(albums, fn(album) {
            elements.album(album, fn(id) {
              Play(model.PlayRequest("album", id, 0))
            })
          }),
        ),
      ])
  }
}

fn albums_for(lists: List(AlbumList), type_: String) -> List(api_models.Album) {
  case list.find(lists, fn(list_) { list_.type_ == type_ }) {
    Ok(list_) -> list_.albums
    Error(_) -> []
  }
}

fn mixed_items(m: Model) -> List(MixedItem) {
  list.interleave([
    list.interleave([
      albums_for(m.albumlists, "recent"),
      albums_for(m.albumlists, "frequent"),
    ])
      |> list.unique
      |> list.map(album_item),
    m.playlists
      |> list.sort(fn(a: api_models.Playlist, b: api_models.Playlist) {
        string.compare(b.updated, a.updated)
      })
      |> list.map(playlist_item),
  ])
  |> list.take(8)
}

fn album_item(album: api_models.Album) {
  MixedItem(
    href: "/album/" <> album.id,
    title: album.name,
    cover_art_id: album.cover_art_id,
    play: model.PlayRequest("album", album.id, 0),
  )
}

fn playlist_item(playlist: api_models.Playlist) {
  MixedItem(
    href: "/playlist/" <> playlist.id,
    title: playlist.name,
    cover_art_id: playlist.cover_art_id,
    play: model.PlayRequest("playlist", playlist.id, 0),
  )
}

fn mixed_card(item: MixedItem) {
  elements.card(
    href: item.href,
    title: item.title,
    cover: cover(item.cover_art_id, item.title),
    play: option.Some(Play(item.play)),
    attrs: [],
  )
}

fn cover(cover_art_id: String, alt: String) {
  case cover_art_id {
    "" ->
      html.div(
        [
          attribute.class(
            "flex h-[72px] w-[72px] flex-none items-center justify-center bg-zinc-900",
          ),
        ],
        [
          html.i(
            [
              attribute.class("ph ph-music-notes-simple text-2xl text-zinc-500"),
            ],
            [],
          ),
        ],
      )
    id ->
      html.img([
        attribute.class("h-[72px] w-[72px] flex-none object-cover"),
        attribute.src(api.cover_url(
          {
            let assert Ok(stg) = storage.create() |> varasto.get("auth")
            stg.auth
          },
          id,
          400,
        )),
        attribute.alt(alt),
        attribute.loading("lazy"),
      ])
  }
}

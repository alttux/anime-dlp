import Foundation

struct LibraryCredit: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let url: String
    let purpose: String
}

struct AppMetadataDTO: Codable {
    let appName: String
    let appId: String
    let version: String
    let appTitle: String
    let summary: String
    let developer: String
    let website: String
    let issueUrl: String
    let licenseName: String
    let licenseUrl: String
    let libraries: [LibraryCredit]
    let defaultDownloadDir: String
    let headers: [String: String]
    let genres: [String]

    enum CodingKeys: String, CodingKey {
        case appName = "app_name"
        case appId = "app_id"
        case version
        case appTitle = "app_title"
        case summary
        case developer
        case website
        case issueUrl = "issue_url"
        case licenseName = "license_name"
        case licenseUrl = "license_url"
        case libraries
        case defaultDownloadDir = "default_download_dir"
        case headers
        case genres
    }
}

struct AnimeItem: Codable, Hashable, Identifiable {
    let id: String
    let shikimoriId: String?
    let title: String
    let titleOrig: String?
    let year: Int?
    let typeLabel: String
    let posterUrl: String?
    var isFullyWatched: Bool
    var watchStatus: String
    let rawItemJson: String

    enum CodingKeys: String, CodingKey {
        case id
        case shikimoriId = "shikimori_id"
        case title
        case titleOrig = "title_orig"
        case year
        case typeLabel = "type_label"
        case posterUrl = "poster_url"
        case isFullyWatched = "is_fully_watched"
        case watchStatus = "watch_status"
        case rawItemJson = "raw_item_json"
    }

    var searchSubtitle: String {
        if let year, year > 0, !typeLabel.isEmpty {
            return "\(year) · \(typeLabel)"
        } else if let year, year > 0 {
            return "\(year)"
        }
        return typeLabel
    }
}

struct CatalogPageDTO: Codable {
    let items: [AnimeItem]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
    }
}

struct GenrePosterDTO: Codable, Identifiable, Hashable {
    var id: String { genre }
    let genre: String
    let posterB64: String

    enum CodingKeys: String, CodingKey {
        case genre
        case posterB64 = "poster_b64"
    }
}

struct FavoriteGroupDTO: Codable, Identifiable {
    var id: String { status }
    let status: String
    let items: [AnimeItem]
}

struct FavoritesGroupedDTO: Codable {
    let totalCount: Int
    let groups: [FavoriteGroupDTO]

    enum CodingKeys: String, CodingKey {
        case totalCount = "total_count"
        case groups
    }
}

struct DetailRowDTO: Codable, Hashable, Identifiable {
    var id: String { label }
    let label: String
    let value: String
}

struct TranslationOptionDTO: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let type: String
    let firstEpisode: Int
    let lastEpisode: Int
    let rawJson: String

    var displayTitle: String {
        "\(type) — \(name)"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case type
        case firstEpisode = "first_episode"
        case lastEpisode = "last_episode"
        case rawJson = "raw_json"
    }
}

struct WatchStateDTO: Codable, Hashable {
    let watchedEpisodes: [Int]
    let positions: [String: Double]
    let formattedPositions: [String: String]
    let isFullyWatched: Bool

    var watchedSet: Set<Int> {
        Set(watchedEpisodes)
    }

    enum CodingKeys: String, CodingKey {
        case watchedEpisodes = "watched_episodes"
        case positions
        case formattedPositions = "formatted_positions"
        case isFullyWatched = "is_fully_watched"
    }
}

struct AnimeDetailsDTO: Codable {
    let shikimoriId: String
    let title: String
    let titleOrig: String?
    let description: String?
    let genres: [String]
    let detailRows: [DetailRowDTO]
    let posterUrl: String?
    let shikimoriUrl: String?
    let duration: Int?
    var isFavorite: Bool
    let isMovie: Bool
    let seriesCount: Int
    let translations: [TranslationOptionDTO]
    let selectedTranslationIndex: Int
    var watchState: WatchStateDTO
    let rawItemJson: String

    enum CodingKeys: String, CodingKey {
        case shikimoriId = "shikimori_id"
        case title
        case titleOrig = "title_orig"
        case description
        case genres
        case detailRows = "detail_rows"
        case posterUrl = "poster_url"
        case shikimoriUrl = "shikimori_url"
        case duration
        case isFavorite = "is_favorite"
        case isMovie = "is_movie"
        case seriesCount = "series_count"
        case translations
        case selectedTranslationIndex = "selected_translation_index"
        case watchState = "watch_state"
        case rawItemJson = "raw_item_json"
    }
}

struct RelatedAnimeDTO: Codable, Hashable, Identifiable {
    let id: String
    let shikimoriId: String?
    let title: String
    let badge: String
    let pictureUrl: String?
    let url: String
    let rawItemJson: String

    enum CodingKeys: String, CodingKey {
        case id
        case shikimoriId = "shikimori_id"
        case title
        case badge
        case pictureUrl = "picture_url"
        case url
        case rawItemJson = "raw_item_json"
    }

    func toAnimeItem() -> AnimeItem {
        AnimeItem(
            id: shikimoriId ?? id,
            shikimoriId: shikimoriId,
            title: title,
            titleOrig: nil,
            year: nil,
            typeLabel: badge,
            posterUrl: pictureUrl,
            isFullyWatched: false,
            watchStatus: "Не начато",
            rawItemJson: rawItemJson
        )
    }
}

struct SettingsDTO: Codable, Equatable {
    var theme: String
    var palette: String
    var downloadDir: String
    var askDownloadFolder: Bool

    enum CodingKeys: String, CodingKey {
        case theme
        case palette
        case downloadDir = "download_dir"
        case askDownloadFolder = "ask_download_folder"
    }
}

struct ImportBackupResultDTO: Codable {
    let ok: Bool
    let settings: SettingsDTO
}

struct DownloadEventDTO: Codable {
    let type: String
    let filename: String?
    let filepath: String?
    let index: Int?
    let total: Int?
    let quality: Int?
    let downloaded: Int?
    let fraction: Double?
    let statusText: String?
    let message: String?
    let title: String?
    let description: String?
    let cancelled: Bool?
    let hasFailures: Bool?
    let topError: String?
    let donePaths: [String]?

    enum CodingKeys: String, CodingKey {
        case type
        case filename
        case filepath
        case index
        case total
        case quality
        case downloaded
        case fraction
        case statusText = "status_text"
        case message
        case title
        case description
        case cancelled
        case hasFailures = "has_failures"
        case topError = "top_error"
        case donePaths = "done_paths"
    }
}

struct PlaybackSessionInitDTO: Codable {
    let playerId: Int
    let episodes: [Int]

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case episodes
    }
}

struct ResolvedEpisodeDTO: Codable {
    let episode: Int
    let qualities: [Int]
    let pickedQuality: Int
    let streamUrl: String
    let hlsUrl: String
    let supportsMp4: Bool
    let streamUrls: [String: String]
    let hlsUrls: [String: String]
    let skipSegments: [[Int]]
    let savedPosition: Double
    let previousEpisode: Int?
    let nextEpisode: Int?

    enum CodingKeys: String, CodingKey {
        case episode
        case qualities
        case pickedQuality = "picked_quality"
        case streamUrl = "stream_url"
        case hlsUrl = "hls_url"
        case supportsMp4 = "supports_mp4"
        case streamUrls = "stream_urls"
        case hlsUrls = "hls_urls"
        case skipSegments = "skip_segments"
        case savedPosition = "saved_position"
        case previousEpisode = "previous_episode"
        case nextEpisode = "next_episode"
    }
}

// MARK: - Navigation Routes

enum AppRoute: Hashable {
    case genre(String)
    case details(AnimeItem)
    case download(item: AnimeItem, translationId: String, episodes: [Int], downloadDir: String)
    case player(item: AnimeItem, translation: TranslationOptionDTO, seriesCount: Int, episode: Int)
}

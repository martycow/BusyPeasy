import Foundation

/// Registers the data sources that live in `Core/Sources`.
enum DataModule {
    static func register(_ hub: DataHub) {
        // the outside world
        hub.register(WeatherSource())
        hub.register(AirSource())
        hub.register(CryptoSource())
        hub.register(FxSource())
        hub.register(StockSource())
        hub.register(NetSource())
        hub.register(HTTPSource())
        hub.register(RSSSource())
        // this Mac
        hub.register(MacSource())
        hub.register(TopSource())
        hub.register(MusicSource())
        hub.register(CalendarSource())
        // computed locally
        hub.register(SkySource())
        hub.register(CountSource())
        hub.register(WorkSource())
        hub.register(QuoteSource())
        hub.register(FunSource())
        hub.register(AnimSource())
        // Stand-in for the music module's `audio.*` source; see AudioPlaceholder.swift. Delete this line at merge.
        hub.register(AudioSource())
    }
}

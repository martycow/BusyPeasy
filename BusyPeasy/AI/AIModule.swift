import Foundation

/// Pictures and widgets made by language models.
///
/// Files of the module:
/// - `AIProviders.swift`: OpenAI, Anthropic and LM Studio behind `AIProvider`; errors in plain words (`AIError`).
/// - `AISettings.swift`: keys (Keychain), the LM Studio address, picked models, "Проверить".
/// - `PixelArt.swift`: target sizes, prompts, the tolerant parser of pictures written as a palette and rows.
/// - `ImageConversion.swift`: a big picture → LED pixels (`ConversionOptions`).
/// - `WidgetGenerator.swift`: the widget prompt built from the live data keys, the answer parser, `WidgetValidator`,
///   and the two generators (`WidgetGenerator`, `PictureGenerator`) with one retry each.
/// - `AIHistory.swift`: recent pictures on disk.
/// - `AIStudioModel.swift`, `AIStudioView.swift`: the "ИИ-студия" screen. `AISettingsView.swift`: the Settings form.
enum AIModule {
    /// Set by the app: opens a widget in the widget editor. While it is nil, "Открыть в редакторе" is hidden.
    static var openInEditor: ((WidgetDefinition) -> Void)?

    static func register(_ hub: DataHub) {
    }

    static func start() {
    }
}

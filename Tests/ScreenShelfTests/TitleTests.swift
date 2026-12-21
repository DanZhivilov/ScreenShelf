import Testing
@testable import ScreenShelf

@Suite struct TitleTests {
    @Test(arguments: [
        ("vscode-django-migrations-ошибка", "Vscode django migrations ошибка"),
        ("запись-2026-12-21-1940-1м24с", "Запись"),
        ("safari-2026-12-14-1937", "Safari"),
        ("safari-2026-12-14-1937-2", "Safari"),
        ("отчёт-10-12", "Отчёт 10-12"),
        ("а-б-в", "А б в"),
        ("Снимок экрана", "Снимок экрана"),
    ])
    func readable(base: String, title: String) {
        #expect(HistoryItem.title(fromBase: base) == title)
    }
}

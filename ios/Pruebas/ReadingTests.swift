import XCTest

/// test1 runs with the server on; test2 afterwards, with it off.
final class ReadingTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func photo(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    @discardableResult
    private func see(_ e: XCUIElement, _ seconds: TimeInterval = 20, line: UInt = #line) -> XCUIElement {
        if !e.waitForExistence(timeout: seconds) { photo("fallo"); XCTFail("no aparece \(e)\n\(app.debugDescription.prefix(6000))", line: line) }
        return e
    }
    private func gone(_ e: XCUIElement, line: UInt = #line) {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: e)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, "sigue ahí \(e)", line: line)
    }
    private func text(_ part: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    private func button(_ part: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", part)).firstMatch }
    private func point(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
    /// iPhone has the tabs at the bottom, iPad at the top; both are buttons with the tab's name.
    private func tab(_ name: String) { see(app.buttons[name].firstMatch).tap() }
    private func pause(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }

    func test1Reading() {
        app.launch()
        let server = see(app.textFields["Servidor"], 60)
        photo("01-entrar")
        server.tap(); server.typeText("http://localhost:8099")
        let user = app.textFields["Usuario"]; user.tap(); user.typeText("prueba")
        app.buttons["Ver la contraseña"].tap()
        let password = see(app.textFields["Contraseña"]); password.tap(); password.typeText("prueba-local-123\n")
        let later = app.buttons.matching(NSPredicate(format: "label IN {'Not Now', 'Ahora no'}")).firstMatch
        if later.waitForExistence(timeout: 4) { later.tap() }

        see(text("Recién llegados"), 30); pause(1); photo("02-leyendo")
        tab("Biblioteca")
        see(button("El faro")); pause(1); photo("03-biblioteca")
        button("El faro").tap()
        see(app.buttons["Descargar"]).tap()
        see(app.buttons["Quitar descarga"]); photo("04-libro")
        app.buttons["Leer"].firstMatch.tap()
        see(text("capítulo uno"), 40); pause(2); photo("05-pagina")

        // The bars, with one tap in the middle; the settings.
        point(0.5, 0.75).tap()
        see(app.buttons["Cerrar el libro"]); photo("06-barras")
        app.buttons["Ajustes de lectura"].tap()
        see(app.buttons["Tema sepia"]).tap(); pause(1); photo("07-ajustes")
        point(0.5, 0.2).tap(); gone(app.navigationBars["Ajustes de lectura"])
        if app.buttons["Índice"].exists { point(0.5, 0.6).tap() }
        gone(app.buttons["Índice"])

        // Two taps at the edge bring the bars and leave the page where it was.
        pause(1)
        point(0.93, 0.6).doubleTap()
        see(app.buttons["Índice"]); pause(1)
        XCTAssertTrue(text("Capítulo uno").exists)
        photo("08-doble-toque")
        point(0.5, 0.6).tap(); gone(app.buttons["Índice"])

        // Underline a word.
        pause(1)
        point(0.35, 0.7).press(forDuration: 1.2)
        let underline = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Subrayar'")).firstMatch
        see(underline, 8); photo("09-menu"); underline.tap()
        pause(1.5); photo("10-subrayado")
        point(0.35, 0.7).tap()
        see(app.buttons["Estilo Ondas"], 8).tap(); pause(1); photo("10b-estilos")
        app.buttons["Color rosa"].tap(); pause(0.5)
        app.swipeDown(velocity: .fast); pause(1.5); photo("10c-ondas")
        point(0.5, 0.88).tap()
        see(app.buttons["Índice"]).tap()
        see(app.buttons["Subrayados"]).tap(); pause(1); photo("11-lista")
        XCTAssertFalse(text("Mantén el dedo").exists, "el subrayado no está en la lista")

        // Go to a chapter from the contents, and come back.
        app.buttons["Capítulos"].tap()
        see(button("Capítulo dos")).tap()
        see(text("capítulo dos")); see(button("Volver al")); photo("12-capitulo-dos")
        button("Volver al").tap()
        see(text("capítulo uno"))

        // Out loud.
        point(0.5, 0.88).tap()
        see(app.buttons["Leer en voz alta"]).tap()
        see(app.buttons["Pausar"], 20); pause(2); photo("13-voz")
        app.buttons["Dejar de escuchar"].tap(); gone(app.buttons["Dejar de escuchar"])

        // Turn pages into the next chapter, and leave.
        for _ in 0..<16 where !text("del capítulo dos").exists { point(0.93, 0.5).tap(); pause(0.8) }
        see(text("del capítulo dos"), 3)
        point(0.5, 0.5).tap()
        see(app.buttons["Buscar en el libro"]).tap()
        let box = see(app.searchFields.firstMatch); box.tap(); box.typeText("mapa\n")
        see(button("…")); photo("14-buscar")
        app.buttons["Listo"].tap()
        see(app.buttons["Cerrar el libro"]).tap()
        see(app.buttons["Continuar"]); photo("15-continuar")

        // The PDF, without downloading it first.
        app.navigationBars.buttons.firstMatch.tap()
        see(button("Apuntes de marea")).tap()
        see(app.buttons["Leer"].firstMatch).tap()
        see(text("Página 1 de 12"), 30); pause(1); photo("16-pdf")
        point(0.5, 0.5).tap()
        see(app.buttons["Índice"]).tap()
        see(button("Segunda parte")).tap()
        see(text("Página 7 de 12")); pause(1); photo("17-pdf-parte-dos")
        point(0.5, 0.5).tap()
        see(app.buttons["Cerrar el libro"]).tap()
        tab("Recap"); pause(2); photo("18-recap")
        tab("Leyendo"); see(text("También en curso")); pause(1); photo("19-inicio")
        app.buttons["Tus subrayados"].tap(); see(button("Compartir los de")); photo("20-cuaderno")
        app.navigationBars.buttons.firstMatch.tap()
        see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Cerrar sesión"]); photo("20b-cuenta")
        app.buttons["Aspecto de la app"].tap()
        see(app.buttons["Plantilla Rosa"]).tap(); pause(1); photo("20c-plantillas")
        app.navigationBars.buttons.firstMatch.tap(); see(app.buttons["Listo"]).tap(); pause(1); photo("20d-inicio-rosa")
        tab("Biblioteca"); pause(1.5); photo("20e-biblioteca-rosa")
    }

    func test2Offline() {
        app.launch()
        tab("Descargas")
        see(button("El faro")); photo("21-sin-conexion")
        button("El faro").tap()
        see(app.buttons["Continuar"]).tap()
        see(text("del capítulo dos"), 30); pause(1); photo("22-reabierto")
    }
}

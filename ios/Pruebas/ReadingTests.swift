import XCTest

/// Each test prepares what it needs, so any of them can run alone and a failure does not hide the rest. They run in alphabetical
/// order against a server with the books of ci/ios/library.mjs; test2Offline runs on its own afterwards, with the server off.
final class ReadingTests: XCTestCase {
    private let app = XCUIApplication()
    /// The questions of the first time would be over everything else.
    private func launch(asking: Bool = false, pencil: Bool = false) {
        app.launchArguments = ["-AppleLanguages", "(es)", "-sin-intro", "YES"] + (asking ? [] : ["-sin-preguntas", "YES"]) + (pencil ? ["-lapiz-dedo", "YES"] : []); app.launch()
    }

    override func setUp() { continueAfterFailure = false }

    // MARK: Looking

    private func photo(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }
    private func fail(_ what: String, line: UInt) { photo("fallo"); XCTFail("\(what)\n\(app.debugDescription.prefix(6000))", line: line) }
    @discardableResult
    private func see(_ e: XCUIElement, _ seconds: TimeInterval = 20, line: UInt = #line) -> XCUIElement {
        if !e.waitForExistence(timeout: seconds) { fail("no aparece \(e)", line: line) }
        return e
    }
    /// Looks again and again until it is so.
    private func until(_ seconds: TimeInterval = 10, _ so: @escaping () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if so() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        } while Date() < end
        return so()
    }
    private func gone(_ e: XCUIElement, line: UInt = #line) { if !until(10, { !e.exists }) { fail("sigue ahí \(e)", line: line) } }
    /// Goes down a list until it is there to be touched.
    @discardableResult
    private func reach(_ e: XCUIElement, line: UInt = #line) -> XCUIElement {
        _ = e.waitForExistence(timeout: 4)
        for _ in 0..<6 where !e.exists || !e.isHittable { app.swipeUp(velocity: .slow); _ = e.waitForExistence(timeout: 1) }
        return see(e, 5, line: line)
    }
    /// Waits for the screen to stop moving: two pictures in a row the same.
    private func still(_ seconds: TimeInterval = 5) {
        var before = XCUIScreen.main.screenshot().pngRepresentation
        _ = until(seconds) {
            let now = XCUIScreen.main.screenshot().pngRepresentation
            defer { before = now }
            return now == before
        }
    }
    private func text(_ part: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    private func button(_ part: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", part)).firstMatch }
    private func button(oneOf names: [String]) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label IN %@", names as NSArray)).firstMatch }
    /// Every page of a chapter is in the tree at once, one beside the other: this one is on the page in sight.
    private func inSight(_ part: String) -> Bool {
        let e = text(part)
        guard e.exists else { return false }
        let x = e.frame.minX
        return x >= 0 && x < app.frame.width
    }
    /// The text of a page takes long to be told on a slow Mac: over 40 seconds has been seen on an iPad.
    private func seePage(_ part: String, line: UInt = #line) { if !until(90, { self.inSight(part) }) { fail("no está a la vista: \(part)", line: line) } }
    private func point(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    // MARK: Getting there

    /// Starts the app, and signs in if it asks to.
    private func enter(picture: Bool = false, line: UInt = #line) {
        launch()
        let server = app.textFields["Servidor"], library = app.buttons["Biblioteca"].firstMatch
        if !until(60, { server.exists || library.exists }) { fail("la app no arranca", line: line) }
        guard server.exists else { return }
        if picture { photo("01-entrar") }
        server.tap()
        if let old = server.value as? String, old != server.placeholderValue, !old.isEmpty { server.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        server.typeText("http://localhost:8099")
        let user = app.textFields["Usuario"]; user.tap(); user.typeText("prueba")
        app.buttons["Ver la contraseña"].tap()
        let password = see(app.textFields["Contraseña"]); password.tap(); password.typeText("prueba-local-123\n")
        let later = button(oneOf: ["Not Now", "Ahora no"])
        if !until(30, { later.exists || library.exists }) { fail("no entra", line: line) }
        // The system offers to keep the password, now or in a moment, over everything else.
        if later.waitForExistence(timeout: 4) { later.tap() }
        see(library, line: line)
    }
    /// The tabs are at the bottom, buttons with the tab's name.
    private func tab(_ name: String, line: UInt = #line) { see(app.buttons[name].firstMatch, line: line).tap() }
    private func back() { app.navigationBars.buttons.firstMatch.tap() }

    /// The page of a book, from the library.
    private func show(_ title: String, line: UInt = #line) {
        tab("Biblioteca")
        see(button(title), line: line).tap()
        see(button(oneOf: ["Leer", "Continuar"]), line: line)
    }
    private func read(_ title: String, line: UInt = #line) {
        show(title, line: line)
        button(oneOf: ["Leer", "Continuar"]).tap()
    }
    private func showBars(line: UInt = #line) {
        if app.buttons["Índice"].exists { return }
        point(0.5, 0.75).tap()
        see(app.buttons["Índice"], line: line)
    }
    private func hideBars(line: UInt = #line) {
        if app.buttons["Índice"].exists { point(0.5, 0.6).tap() }
        gone(app.buttons["Índice"], line: line)
    }
    private func closeBook(line: UInt = #line) {
        showBars(line: line)
        app.buttons["Cerrar el libro"].tap()
        see(button(oneOf: ["Leer", "Continuar"]), line: line)
    }
    /// Opens an epub at the beginning of a chapter, wherever it had been left, with nothing over the page.
    private func open(_ title: String, chapter: String, line: UInt = #line) {
        read(title, line: line)
        see(app.webViews.firstMatch, 40, line: line)
        see(text("del capítulo"), 90, line: line)
        still()
        showBars(line: line)
        app.buttons["Índice"].tap()
        see(button("Capítulo \(chapter)"), line: line).tap()
        seePage("Párrafo 1 del capítulo \(chapter)", line: line)
        if app.buttons["Quedarse aquí"].waitForExistence(timeout: 3) { app.buttons["Quedarse aquí"].tap(); gone(app.buttons["Quedarse aquí"], line: line) }
        still()
    }
    /// What is written under the page: "12 de 40".
    private var foot: XCUIElement { app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "\\d+ de \\d+.*")).firstMatch }
    private func nextPage() {
        let before = foot.exists ? foot.label : ""
        point(0.93, 0.5).tap()
        _ = until(4) { self.foot.exists && self.foot.label != before }
        still(3)
    }
    private var underline: XCUIElement { anything("Subrayar") }
    private func anything(_ label: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch }
    private func button(with part: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    /// Something in the menu over selected text. What does not fit is behind an arrow at its end.
    private func choose(_ name: String, line: UInt = #line) {
        let entry = anything(name), more = ["Forward", "Show more items", "Show More Items", "Next", "Avanzar", "Siguiente", "Adelante", "Mostrar más ítems", "Mostrar más"]
        _ = until(8) { entry.exists || self.underline.exists }
        for _ in 0..<4 where !entry.exists || !entry.isHittable {
            let arrow = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", more as NSArray)).firstMatch
            guard arrow.exists else { break }
            arrow.tap()
            _ = until(2) { entry.exists && entry.isHittable }
        }
        see(entry, 3, line: line).tap()
    }

    // MARK: With the server

    func test1Reading() {
        enter(picture: true)
        see(text("Recién llegados"), 30); still(); photo("02-leyendo")
    }

    func test3Download() {
        enter()
        tab("Biblioteca")
        see(button("El faro")); still(); photo("03-biblioteca")
        button("El faro").tap()
        let done = button(oneOf: ["Descargado", "Quitar descarga"]), get = app.buttons["Descargar"]
        XCTAssertTrue(until(20) { done.exists || get.exists })
        if !done.exists { get.tap() }
        see(done); photo("04-libro")
    }

    func test4BarsAndSettings() {
        enter(); open("El faro", chapter: "uno")
        see(text("capítulo uno")); photo("05-pagina")

        // The bars, with one tap in the middle; the settings.
        point(0.5, 0.75).tap()
        see(app.buttons["Cerrar el libro"]); photo("06-barras")
        app.buttons["Ajustes de lectura"].tap()
        see(app.buttons["Tema sepia"]).tap()
        XCTAssertTrue(until { self.app.buttons["Tema sepia"].isSelected }); still(); photo("07-ajustes")
        app.buttons["Tema automático"].tap()
        point(0.5, 0.2).tap(); gone(app.navigationBars["Ajustes de lectura"])
        hideBars(); still()

        // Two taps at the edge bring the bars and leave the page where it was.
        point(0.93, 0.6).doubleTap()
        see(app.buttons["Índice"]); still()
        XCTAssertTrue(text("Capítulo uno").exists)
        photo("08-doble-toque")
        hideBars()
    }

    func test5Underline() {
        enter(); open("El faro", chapter: "uno")
        point(0.35, 0.7).press(forDuration: 1.2)
        see(underline, 8); photo("09-menu"); underline.tap()
        gone(underline); still(); photo("10-subrayado")
        point(0.35, 0.7).tap()
        see(app.buttons["Estilo Ondas"], 8)
        for style in ["Relleno", "Rotulador", "Línea", "Doble línea", "Punteado", "Ondas", "Rayas", "Lunares", "Cuadros", "Recuadro", "Tachado"] {
            XCTAssertTrue(app.buttons["Estilo \(style)"].exists, "falta el estilo \(style)")
        }
        app.buttons["Estilo Ondas"].tap()
        XCTAssertTrue(until { self.app.buttons["Estilo Ondas"].isSelected }); photo("10b-estilos")
        app.buttons["Color rosa"].tap()
        XCTAssertTrue(until { self.app.buttons["Color rosa"].isSelected })
        app.swipeDown(velocity: .fast) // opened in full, it first goes back to half
        if app.buttons["Color rosa"].waitForExistence(timeout: 2) { app.swipeDown(velocity: .fast) }
        gone(app.buttons["Color rosa"]); still(); photo("10c-ondas")
        point(0.5, 0.88).tap()
        see(app.buttons["Índice"]).tap()
        see(app.buttons["Subrayados"]).tap()
        XCTAssertTrue(until { self.app.buttons["Subrayados"].isSelected }); still(); photo("11-lista")
        XCTAssertFalse(text("Mantén el dedo").exists, "el subrayado no está en la lista")
    }

    /// Goes to a chapter from the contents, and comes back.
    func test6Contents() {
        enter(); open("El faro", chapter: "uno")
        showBars(); app.buttons["Índice"].tap()
        see(button("Capítulo dos")).tap()
        seePage("Párrafo 1 del capítulo dos"); see(button("Volver al")); photo("12-capitulo-dos")
        button("Volver al").tap()
        seePage("Párrafo 1 del capítulo uno")
    }

    func test7OutLoud() {
        enter(); open("El faro", chapter: "uno")
        point(0.5, 0.88).tap()
        see(app.buttons["Leer en voz alta"]).tap()
        see(app.buttons["Pausar"], 20); photo("13-voz")
        app.buttons["Dejar de escuchar"].tap(); gone(app.buttons["Dejar de escuchar"])
    }

    func test8TurnPagesAndSearch() {
        enter(); open("El faro", chapter: "uno")
        for _ in 0..<16 where !inSight("Párrafo 1 del capítulo dos") { nextPage() }
        XCTAssertTrue(inSight("Párrafo 1 del capítulo dos"), "pasando páginas no se llega al capítulo dos")
        showBars()
        see(app.buttons["Buscar en el libro"]).tap()
        let box = see(app.textFields["Buscar en el libro"]); box.tap(); box.typeText("mapa\n")
        see(button("…")); photo("14-buscar")
        app.buttons["Listo"].tap()
        see(app.buttons["Cerrar el libro"]).tap()
        see(app.buttons["Continuar"]); photo("15-continuar")
    }

    /// The PDF, without downloading it first.
    func test9Pdf() {
        enter(); read("Apuntes de marea")
        see(text("de 12"), 60)
        if !text("Página 1 de 12").exists { // read before: back to the start
            showBars(); app.buttons["Índice"].tap(); see(button("Primera parte")).tap()
        }
        see(text("Página 1 de 12"), 30); still(); photo("16-pdf")
        showBars()
        app.buttons["Índice"].tap()
        see(button("Segunda parte")).tap()
        see(text("Página 7 de 12")); still(); photo("17-pdf-parte-dos")
        closeBook()
    }

    func testARecapHomeAndNotebook() {
        enter()
        if !text("También en curso").waitForExistence(timeout: 10) { // it takes two books begun
            open("El faro", chapter: "dos"); closeBook()
            app.terminate(); enter()
            read("Apuntes de marea"); see(text("de 12"), 60); showBars(); app.buttons["Índice"].tap(); see(button("Segunda parte")).tap(); see(text("Página 7 de 12")); closeBook()
        }
        tab("Recap"); see(text("leído")); still(); photo("18-recap")
        tab("Leyendo"); see(text("También en curso")); still(); photo("19-inicio")
        app.buttons["Tus subrayados"].tap()
        if !button("Compartir los de").waitForExistence(timeout: 8) { // nothing underlined yet
            app.terminate(); enter(); open("El faro", chapter: "dos")
            point(0.35, 0.7).press(forDuration: 1.2); see(underline, 8).tap(); gone(underline)
            closeBook(); tab("Leyendo"); see(app.buttons["Tus subrayados"]).tap()
        }
        see(button("Compartir los de")); photo("20-cuaderno")
    }

    func testBTemplates() {
        enter()
        see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Aspecto de la app"]); photo("20b-cuenta")
        app.buttons["Aspecto de la app"].tap()
        see(app.buttons["Plantilla Rosa"]).tap()
        XCTAssertTrue(until { self.app.buttons["Plantilla Rosa"].isSelected }, "la plantilla no cambia")
        XCTAssertFalse(app.buttons["Plantilla Ratona"].isSelected)
        still(); photo("20c-plantillas")
        for _ in 0..<6 where !app.buttons["Icono Papel"].isHittable { app.swipeUp() }
        still(); photo("75-iconos")
        back(); see(app.buttons["Listo"]).tap(); see(text("Recién llegados")); still(); photo("20d-inicio-rosa")
        tab("Biblioteca"); see(button("El faro")); still(); photo("20e-biblioteca-rosa")
        // It is still there after starting again; and as it was, for the other tests.
        app.terminate(); enter()
        see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Aspecto de la app"]).tap()
        XCTAssertTrue(see(app.buttons["Plantilla Rosa"]).isSelected, "la plantilla se olvida")
        app.buttons["Plantilla Ratona"].tap()
        XCTAssertTrue(until { self.app.buttons["Plantilla Ratona"].isSelected })
    }

    /// With a book by Ana Ruiz begun, the app offers the first of her series, and says why.
    func testCRecommendations() {
        enter()
        let idea = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Empieza una serie de Ana Ruiz'")).firstMatch
        if !idea.waitForExistence(timeout: 10) {
            open("El faro", chapter: "dos"); closeBook(); tab("Leyendo")
        }
        see(text("Para ti"), 30)
        see(idea)
        for _ in 0..<8 where !idea.isHittable { app.swipeUp() }
        still(); photo("23-para-ti")
    }

    // MARK: How a page is laid out

    private func ink(to end: CGFloat, from start: CGFloat = 0) -> PageInk { PageInk(XCUIScreen.main.screenshot(), from: start, to: end) }

    /// A page in the middle of a chapter of plain text reaches its foot.
    func testDPagesAreFull() {
        enter(); open("El largo invierno", chapter: "dos")
        see(foot)
        nextPage()
        for n in 1...3 {
            nextPage()
            let end = Double(foot.frame.minY), page = ink(to: foot.frame.minY - 1)
            if n == 1 { photo("24-pagina-llena") }
            XCTAssertGreaterThan(page.lines.count, 8, "no se distinguen las líneas")
            let blank = end - (page.lines.last?.bottom ?? 0)
            if blank > page.step * 1.5 + 8 { photo("fallo") } // less than a line that did not fit, and the margin of the foot
            XCTAssertLessThanOrEqual(blank, page.step * 1.5 + 8, "queda en blanco al pie: \(blank) puntos, con líneas de \(page.step)")
        }
    }

    /// With the bars up the same lines are in sight, first and last included.
    func testEBarsCoverNoText() {
        enter(); open("El largo invierno", chapter: "dos")
        see(foot)
        nextPage(); nextPage()
        let before = ink(to: foot.frame.minY - 1).lines.count
        XCTAssertGreaterThan(before, 8, "no se distinguen las líneas")
        showBars(); still(); photo("25-barras-sin-tapar")
        let top = app.buttons["Cerrar el libro"].frame.maxY, slider = app.sliders["Posición en el libro"].frame
        // The bar at the foot begins with a line of its own, over the slider: the percentage is on it.
        let percents = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "\\d+.%")).allElementsBoundByIndex.map { $0.frame }.filter { $0.minY > slider.minY - 60 && $0.minY < slider.maxY }
        let bottom = min(slider.minY, percents.map(\.minY).min() ?? slider.minY) - 8
        let after = ink(to: bottom, from: top + 1).lines.count
        XCTAssertEqual(after, before, "las barras tapan alguna línea")
    }

    // MARK: What stays on this device

    /// A list made from the page of a book, and the backup that takes it along.
    func testFListAndBackup() {
        enter(); show("Marea baja")
        app.buttons["Más opciones"].firstMatch.tap()
        see(app.buttons["Añadir a una lista"]).tap()
        see(button("Lista nueva")).tap()
        let name = see(app.alerts.textFields.firstMatch); name.tap(); name.typeText("Verano")
        app.alerts.buttons["Crear"].tap(); gone(app.alerts.firstMatch)
        back()
        see(app.buttons["Ordenar y filtrar"].firstMatch).tap(); see(app.buttons["Mis listas"]).tap()
        see(button(with: "Verano")).tap()
        see(button(with: "Marea baja")); still(); photo("26-lista")

        app.terminate(); enter() // the first screen again, whichever this was
        see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Copia de seguridad"]).tap()
        see(app.buttons["Guardar una copia"], 30); see(app.buttons["Recuperar una copia"]); photo("27-copia")
    }

    /// The stars of a finished book are still there after starting again.
    func testGOpinion() {
        enter(); show("Bajamar")
        app.buttons["Más opciones"].firstMatch.tap()
        let done = app.buttons["Marcar como terminado"], undone = app.buttons["Marcar como no leído"]
        XCTAssertTrue(until { done.exists || undone.exists })
        if done.exists { done.tap() } else { point(0.5, 0.95).tap() }
        let four = see(app.buttons["4 estrellas"])
        for _ in 0..<3 where !four.isHittable { app.swipeUp() }
        if !four.isSelected { four.tap() }
        XCTAssertTrue(until { four.isSelected }, "no se quedan las estrellas"); still(); photo("28-opinion")
        app.terminate(); enter(); show("Bajamar")
        XCTAssertTrue(until(20) { self.app.buttons["4 estrellas"].isSelected }, "la opinión se olvida")
        app.buttons["Más opciones"].firstMatch.tap(); see(undone).tap() // as it was, for the other tests
        see(app.buttons["Leer"])
    }

    /// A thumb stays chosen after starting again, one takes the other's place, and it can be taken back.
    func testGThumbs() {
        enter(); show("Mar de fondo")
        let up = see(app.buttons["Me gusta"]), down = app.buttons["No me gusta"]
        if up.isSelected { up.tap() }
        up.tap(); XCTAssertTrue(until { up.isSelected }, "no se queda el me gusta"); still(); photo("29-me-gusta")
        down.tap(); XCTAssertTrue(until { down.isSelected && !up.isSelected }, "los dos a la vez")
        app.terminate(); enter(); show("Mar de fondo")
        XCTAssertTrue(until(20) { down.isSelected }, "se olvida")
        down.tap(); XCTAssertTrue(until { !down.isSelected && !up.isSelected }, "no se puede quitar")
    }

    /// The questions, and choosing books by sliding them.
    func testJAdmin() {
        enter(); see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Administración"]).tap()
        see(text("ocupan los libros")); still(); photo("40-panel")
        reach(app.buttons["Subir libros"]); reach(app.buttons["Todos los libros"]).tap(); see(button("El faro, Ana")).tap() // not the one of the screen underneath
        see(anything("Cambiar la portada")); still(); photo("41-editar")
        let year = app.textFields["Año"]
        for _ in 0..<4 where !year.exists || !year.isHittable { app.swipeUp() }
        see(year)
        year.tap(); year.typeText("1987"); app.buttons["Guardar"].tap()
        see(text("Guardado")); photo("42-guardado")
        back(); see(button("El faro, Ana")); back(); reach(button("Usuarios e invitaciones")).tap(); see(app.buttons["Invitar con un código"]).tap()
        see(text("Vale 7 días")); still(); photo("43-invitar")
    }

    /// Several books changed at once, and put back as they were.
    func testJBatch() {
        enter(); see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Administración"]).tap()
        reach(button("Salud de la biblioteca")).tap(); still(); photo("48-salud"); back()
        if !app.buttons["Todos los libros"].waitForExistence(timeout: 4) { app.swipeDown() }
        reach(app.buttons["Todos los libros"]).tap(); see(button("El faro, Ana"))
        see(app.buttons["Filtrar"].firstMatch).tap(); see(app.buttons["Elegir varios"]).tap()
        see(button("El faro, Ana")).tap(); see(button("Bajamar, Ana")).tap()
        see(app.buttons["Cambiar"].firstMatch).tap(); still(); photo("49-varios")
        let field = see(app.textFields["Serie"].firstMatch); field.tap(); field.typeText("Prueba")
        see(app.buttons["Aplicar"].firstMatch).tap()
        see(text("2 libros cambiados")); still(); photo("49b-cambiados")
        see(app.buttons["Deshacer"].firstMatch).tap(); see(text("Deshecho"))
    }
    func testJDevicesAndDiagnosis() {
        enter(); see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Dispositivos con tu cuenta"]).tap()
        see(text("Este dispositivo")); still(); photo("50-dispositivos"); back()
        reach(app.buttons["Diagnóstico"]).tap(); see(text("Conexión")); still(); photo("51-diagnostico"); reach(app.buttons["Copiar el diagnóstico"])
    }

    func testJLinkAndNotices() {
        enter(); see(app.buttons["Avisos"]).tap(); see(text("Nada nuevo")); photo("44-avisos"); back()
        see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Vincular otro dispositivo"]).tap()
        see(text("Caduca en")); still(); photo("45-vincular")
    }

    func testJRequest() {
        enter(); tab("Biblioteca"); see(app.buttons["Pedir un libro"]).tap()
        let box = see(app.textFields["Título, autor o serie"]); box.tap(); box.typeText("Barrio inexistente")
        still(); photo("46a-buscar")
        see(button("Pedir «Barrio inexistente»"), 40).tap(); see(app.buttons["Enviar la petición"]); still(); photo("46b-peticion"); app.buttons["Enviar la petición"].tap()
        see(text("Pedido")); still(); photo("46-pedido")
        app.buttons["Borrar lo escrito"].tap(); see(button("Tus peticiones (")); see(text("Barrio inexistente")); still(); photo("47-peticiones")
    }

    /// A book that is not right, told of while reading it; how it is going; and answered by whoever runs the library.
    func testJReport() {
        enter(); open("El faro", chapter: "uno"); see(text("capítulo uno")); showBars()
        see(app.buttons["Opciones del libro"]).tap(); see(app.buttons["Avisar de un problema"]).tap()
        see(app.buttons["No funciona bien"]).tap(); let cause = see(app.buttons["Letras raras"]), send = app.buttons["Enviar el aviso"]
        XCTAssertTrue(until { cause.frame.maxY <= send.frame.minY }, "los motivos quedan detrás del botón"); still(); cause.tap()
        XCTAssertTrue(until { self.app.buttons["Letras raras"].isSelected }); still(); photo("48a-avisar")
        app.buttons["Enviar el aviso"].tap(); gone(app.navigationBars["Avisar de un problema"]); closeBook()
        back(); see(app.buttons["Pedir un libro"]).tap(); see(button("Avisar de un libro")); see(button("Tus avisos (")).tap()
        see(text("No funciona bien")); see(text("Letras raras")); still(); photo("48b-avisos")
    }

    /// The volume missing in a series, asked for with one tap.
    func testJGaps() {
        enter(); tab("Biblioteca"); see(app.buttons["Pedir un libro"]).tap(); see(button("Series incompletas")).tap()
        see(text("Inspectora Vidal")); let two = "Pedir el tomo 2 de Inspectora Vidal"
        if !app.buttons["Tomo 2 pedido"].exists { still(); photo("48-series-incompletas"); see(app.buttons[two]).tap() }
        see(app.buttons["Tomo 2 pedido"]); still(); photo("49-tomo-pedido")
        XCTAssertFalse(text("La costa").exists, "a La costa no le falta nada")
        back(); see(text("Inspectora Vidal 2"))
    }

    /// In greys, the app and the open book; and in colour again.
    func testPPaper() {
        enter(); see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Aspecto de la app"]).tap()
        see(app.buttons["En toda la app"]).tap(); still()
        XCTAssertTrue(until { PageInk.colour(XCUIScreen.main.screenshot()) < 6 }, "quedan colores en los ajustes"); photo("60-papel-ajustes")
        back(); see(app.buttons["Listo"]).tap(); see(text("Recién llegados")); still(); photo("61-papel-inicio")
        XCTAssertLessThan(PageInk.colour(XCUIScreen.main.screenshot()), 6, "quedan colores en el inicio")
        open("El faro", chapter: "uno"); see(text("capítulo uno")); still(); photo("62-papel-libro")
        XCTAssertLessThan(PageInk.colour(XCUIScreen.main.screenshot()), 6, "quedan colores en el libro")
        nextPage(); still(); showBars(); app.buttons["Ajustes de lectura"].tap(); see(app.buttons["Al leer"]).tap(); still(); photo("63-papel-lectura")
        XCTAssertTrue(until { PageInk.colour(XCUIScreen.main.screenshot()) < 6 }, "quedan colores al leer")
        point(0.5, 0.2).tap(); gone(app.navigationBars["Ajustes de lectura"]); closeBook(); still(); photo("64-papel-solo-leer")
        // This book's own page has hardly any colour; the covers in the library do.
        tab("Biblioteca"); still(); photo("65-papel-biblioteca")
        XCTAssertTrue(until { PageInk.colour(XCUIScreen.main.screenshot()) > 12 }, "la biblioteca sigue sin colores")
        tab("Leyendo"); see(app.buttons["Tu cuenta"]).tap(); see(app.buttons["Aspecto de la app"]).tap(); see(app.buttons["No"]).tap()
        XCTAssertTrue(until { self.app.buttons["No"].isSelected })
    }

    /// The logo comes out on opening, by itself gives way to the app, and a touch goes past it.
    func testKIntro() {
        let first = app.buttons["Biblioteca"].firstMatch, server = app.textFields["Servidor"]
        app.launchArguments = ["-AppleLanguages", "(es)", "-sin-preguntas", "YES", "-intro-espera", "15"]; app.launch()
        if !until(60, { first.exists || server.exists }) { fail("la app no arranca", line: #line) }
        RunLoop.current.run(until: Date().addingTimeInterval(2)); photo("74-intro")
        let covered = { PageInk.intro(XCUIScreen.main.screenshot()) }
        XCTAssertTrue(covered(), "la presentación no tapa la app")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(until(5) { !covered() && (first.isHittable || server.isHittable) }, "un toque no pasa la presentación")
        app.terminate(); app.launchArguments = ["-AppleLanguages", "(es)", "-sin-preguntas", "YES"]; app.launch()
        XCTAssertTrue(until(30) { !covered() && (first.isHittable || server.isHittable) }, "la presentación no se va sola")
    }

    /// The whole app in another language, and the choice of one inside.
    func testKLanguages() {
        enter(); app.terminate()
        app.launchArguments = ["-AppleLanguages", "(de)", "-sin-preguntas", "YES", "-sin-intro", "YES"]; app.launch()
        tab("Entdecken"); see(app.buttons["Interessiert mich"]); still(); photo("50-de-descubrir")
        tab("Bibliothek"); see(app.buttons["Genres"]); still(); photo("51-de-biblioteca")
        app.buttons["Genres"].tap(); still(); photo("52-de-generos"); back()
        tab("Rückblick"); still(); photo("53-de-recap")
        tab("Lesen"); see(app.buttons["Dein Konto"]).tap(); see(app.buttons["Sprache der App"]); still(); photo("54-de-cuenta")
        app.terminate()
        // Without a language in the arguments, which would win over the one chosen inside.
        app.launchArguments = ["-sin-preguntas", "YES", "-sin-intro", "YES"]; app.launch()
        see(app.buttons["Your account"]).tap(); see(app.buttons["Language of the app"]).tap()
        see(app.buttons["Français"]).tap(); see(app.navigationBars["Langue de l’app"]); still(); photo("55-idiomas")
        see(app.buttons["Celle de l’appareil"]).tap(); see(app.navigationBars["Language of the app"])
    }

    func testGDiscover() {
        enter(); tab("Descubrir")
        see(app.buttons["Cambiar tus gustos"]).tap()
        see(text("¿Qué te gusta leer?")); still(); photo("35-gustos")
        app.buttons["Suspense"].tap(); XCTAssertTrue(until { self.app.buttons["Suspense"].isSelected })
        for _ in 0..<5 { app.buttons["Seguir"].tap() }
        see(text("¿Tienes autores favoritos?")); still(); photo("36-autores")
        app.buttons["Empezar a descubrir"].tap()
        let yes = see(app.buttons["Me interesa"]), no = app.buttons["Pasar"]
        XCTAssertTrue(until(60) { yes.isEnabled }, "no sale ningún libro"); still(); photo("37-descubrir")
        // Those with something to say about them come first, and reading that does not throw the card away.
        XCTAssertFalse(text("Este libro no tiene resumen").exists, "sale primero uno sin resumen")
        let back = app.buttons["Deshacer"]
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.3))); still()
        XCTAssertFalse(back.isEnabled, "al subir el texto se va la tarjeta")
        see(app.buttons["¿Qué te apetece?"]).tap(); see(app.buttons["Que enganche"]); still(); photo("37b-apetece"); see(app.buttons["Todo"]).tap()
        XCTAssertTrue(until(60) { yes.isEnabled })
        no.tap()
        XCTAssertTrue(until(20) { back.isEnabled }, "no se puede deshacer"); back.tap()
        XCTAssertTrue(until(20) { yes.isEnabled })
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.42)))
        see(text("Guardado en Quiero leer"), 10); still(); photo("38-siguiente")
        XCTAssertTrue(until(20) { back.isEnabled }); back.tap() // as it was, for the other tests
    }

    func testGGenres() {
        enter(); tab("Biblioteca"); see(button("Géneros")).tap()
        see(app.navigationBars["Géneros"]); still(); photo("39-generos")
    }

    func testGProfile() {
        enter(); tab("Recap")
        let way = button("Tu perfil de lector")
        for _ in 0..<5 where !(way.exists && way.isHittable) { app.swipeUp() }
        see(way).tap()
        see(app.navigationBars["Tu perfil de lector"]); see(text("Autores"), 30); still(); photo("33-perfil")
        app.swipeUp(); still(); photo("34-perfil-abajo")
    }

    func testHWord() {
        enter(); open("El faro", chapter: "uno")
        point(0.35, 0.7).press(forDuration: 1.2)
        choose("Guardar palabra"); photo("29-palabra")
        closeBook(); tab("Leyendo")
        see(app.buttons["Tus subrayados"]).tap(); see(button("Mis palabras")).tap()
        see(button("Repasar")); XCTAssertTrue(button(with: "El faro").exists, "la palabra no dice de qué libro es"); still(); photo("30-palabras")
    }

    /// The words of the page of ci/ios/library.mjs are near its top: "Pagina 1", in large letters.
    func testIPdfHighlight() {
        enter(); read("Apuntes de marea")
        see(text("de 12"), 60)
        if !text("Página 1 de 12").exists { showBars(); app.buttons["Índice"].tap(); see(button("Primera parte")).tap() }
        let label = see(text("Página 1 de 12"), 30); hideBars(); still()
        // The page is as large as fits over the line at the foot, and in the middle; the words lie from 60 to 250 of its 595 across.
        let area = CGRect(x: 0, y: 0, width: app.frame.width, height: label.frame.minY), words = text("Pagina 1")
        let scale = min(area.width / 595, area.height / 842)
        var spot = CGPoint(x: area.midX - 595 * scale / 2 + 120 * scale, y: area.midY - 842 * scale / 2 + 187 * scale)
        if words.exists, words.frame.height > 5, words.frame.height < area.height / 3 { spot = CGPoint(x: words.frame.minX + words.frame.width / 3, y: words.frame.midY) }
        let place = point(0, 0).withOffset(CGVector(dx: spot.x, dy: spot.y))
        // PDFKit takes a moment to know where its words are.
        for _ in 0..<3 where !underline.exists { place.press(forDuration: 1.2); _ = underline.waitForExistence(timeout: 5) }
        choose("Subrayar"); gone(underline)
        see(app.buttons["Estilo Ondas"], 8).tap(); still(); photo("31-pdf-subrayado")
        // On the page, over the bar of colours: a tap on the bar itself is not for the page.
        point(0.5, 0.63).tap(); see(app.buttons["Índice"]); app.buttons["Índice"].tap(); see(app.buttons["Subrayados"]).tap()
        see(button(with: "Pagina")); photo("32-pdf-lista")
    }

    func testLDuel() {
        enter(); tab("Descubrir"); see(app.buttons["Duelo de libros"]).tap()
        see(text("¿Cuál leerías antes?"), 60); still(); photo("70-duelo")
        let end = text("Tu próxima lectura")
        for _ in 0..<8 where !end.exists { point(0.3, 0.33).tap(); still(3) }
        see(end, 5); photo("71-duelo-fin")
        XCTAssertTrue(app.buttons["Otro duelo"].exists || until(2) { self.app.swipeUp(); return self.app.buttons["Otro duelo"].exists })
    }
    func testLProfile() {
        enter(); tab("Recap"); app.swipeUp(); see(button("Tu perfil de lector")).tap()
        see(text("Géneros"), 40); still(); photo("72-perfil")
        see(app.buttons["Compartir tu perfil"], 20)
    }

    // MARK: The pencil, with the finger standing in for it

    private func draw(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) { point(x1, y1).press(forDuration: 0.05, thenDragTo: point(x2, y2)) }
    private func inked(from: Double, to: Double) -> Bool { !ink(to: app.frame.height * to, from: app.frame.height * from).lines.isEmpty }

    /// The page has a picture in its middle, and the stroke is right under it. Page and stroke shrink together while writing: it is not looked for at one height.
    private func written() -> Bool { PageInk(XCUIScreen.main.screenshot(), from: app.frame.height * 0.45, to: app.frame.height * 0.695, paper: 255).lines.count > 1 }
    func testIPencilWrites() {
        enter(); app.terminate(); launch(pencil: true)
        read("Apuntes de marea"); see(text("de 12"), 60)
        if !text("Página 1 de 12").exists { showBars(); app.buttons["Índice"].tap(); see(button("Primera parte")).tap() }
        see(text("Página 1 de 12"), 30); hideBars(); still()
        // The page has a picture in its middle, and the tools take the foot: between them it is white.
        // The first stroke opens the canvas and is already on it.
        draw(0.3, 0.64, 0.7, 0.66)
        see(app.buttons["Listo"], 8); still(); photo("60-lapiz-escribir")
        // The canvas of a simulated iPhone takes a while to draw for the first time: late is not lost.
        XCTAssertTrue(until(12) { self.written() }, "el primer trazo se ha perdido")
        // One more on the canvas, and taken back.
        draw(0.3, 0.705, 0.7, 0.72); still()
        XCTAssertTrue(inked(from: 0.697, to: 0.735), "no se puede escribir en el lienzo")
        see(app.buttons.matching(NSPredicate(format: "label IN %@", ["Deshacer", "Undo"] as NSArray)).firstMatch).tap(); still()
        XCTAssertFalse(inked(from: 0.697, to: 0.735), "deshacer no quita el trazo")
        app.buttons["Página siguiente"].tap(); still()
        XCTAssertFalse(written(), "el trazo ha pasado a la otra página")
        app.buttons["Página anterior"].tap(); still()
        XCTAssertTrue(written(), "el trazo no vuelve con su página")
        app.buttons["Listo"].tap(); gone(app.buttons["Listo"]); still(); photo("61-lapiz-escrito")
        XCTAssertTrue(written(), "lo escrito no se ve al leer")
        // And it is there another day.
        app.terminate(); launch()
        read("Apuntes de marea"); see(text("Página 1 de 12"), 60); hideBars(); still(); photo("62-lapiz-guardado")
        XCTAssertTrue(written(), "lo escrito no se ha guardado")
    }

    func testIPencilHighlights() {
        enter(); app.terminate(); launch(pencil: true)
        open("El faro", chapter: "dos")
        draw(0.3, 0.6, 0.7, 0.6)
        see(app.buttons["Estilo Ondas"], 8); still(); photo("63-lapiz-subrayado")
    }

    // MARK: The menu under the title

    func testNReviewAndGoTo() {
        enter(); open("El largo invierno", chapter: "dos"); nextPage()
        showBars(); see(app.buttons["Opciones del libro"]).tap(); still(); photo("80-menu-libro")
        see(app.buttons["Repasar lo último"]).tap(); see(app.navigationBars["¿Por dónde ibas?"]); still(); photo("81-repasar")
        app.navigationBars.buttons["Listo"].tap(); gone(app.navigationBars["¿Por dónde ibas?"])
        closeBook()
        read("Apuntes de marea"); see(text("de 12"), 60); showBars()
        see(app.buttons["Opciones del libro"]).tap(); see(app.buttons["Ir a…"]).tap()
        let box = see(app.alerts.textFields.firstMatch); box.tap(); box.typeText("7"); app.alerts.buttons["Ir"].tap()
        see(text("Página 7 de 12"), 20); still(); photo("82-ir-a")
    }

    /// Who has come up so far, and a day to finish by.
    func testNNamesAndPlan() {
        enter(); open("El faro", chapter: "dos"); nextPage()
        showBars(); see(app.buttons["Opciones del libro"]).tap(); see(app.buttons["Personajes y lugares"]).tap()
        see(app.navigationBars["Personajes y lugares"]); see(button("Clara"), 20); still(); photo("83-personajes")
        button("Clara").tap(); see(app.navigationBars["Clara"], 15); still(); photo("84-quien-es"); app.navigationBars.buttons["Listo"].firstMatch.tap(); gone(app.navigationBars["Clara"])
        closeBook()
        tab("Biblioteca"); see(button("El faro")).tap()
        see(app.buttons["Más opciones"]).tap(); see(app.buttons["Terminar para un día"]).tap(); see(app.buttons["Guardar"]); still(); photo("85-plan"); app.buttons["Guardar"].tap()
        see(text("Hoy, hasta el"), 15); still(); photo("86-plan-ficha")
        button("Hoy, hasta el").tap(); see(app.buttons["Quitar el plan"]).tap(); gone(text("Hoy, hasta el"))
    }

    /// Only the plain keys: those together with command did nothing in the simulator, and why is not known. Try them on a device.
    func testNKeyboard() {
        enter(); read("Apuntes de marea"); see(text("de 12"), 60); still()
        // One page, not two: the page of a PDF might listen to the arrows as well.
        let at = Int(see(text("de 12")).label.split(separator: " ").compactMap { Int($0) }.first ?? 1), onward = at < 11
        app.typeKey(onward ? .rightArrow : .leftArrow, modifierFlags: [])
        see(text("Página \(onward ? at + 1 : at - 1) de 12"), 10); still(); see(text("Página \(onward ? at + 1 : at - 1) de 12"), 1)
    }

    // MARK: Lists that make themselves, and filters

    func testMListsOfTheirOwn() {
        enter(); tab("Biblioteca")
        see(app.buttons["Ordenar y filtrar"].firstMatch).tap(); see(app.buttons["Mis listas"]).tap()
        for (n, name) in ["Casi terminados", "Siguiente de tus series", "Los dejaste a medias"].enumerated() {
            see(button(name)).tap(); see(app.navigationBars[name]); still(); photo("7\(n)-lista-\(n)"); back()
            see(button("Casi terminados"))
        }
    }
    /// Two at once, and each taken off by its chip.
    func testMFilters() {
        enter(); tab("Biblioteca"); see(button("El faro"))
        see(app.buttons["Ordenar y filtrar"].firstMatch).tap(); see(app.buttons["PDF"]).tap()
        see(button("Apuntes")); gone(button("El faro")); still(); photo("73-filtro-pdf")
        see(app.buttons["Quitar el filtro PDF"]).tap()
        see(button("El faro"))
    }

    /// The last one: leaves on the device what test2Offline looks for.
    func testZReadyForOffline() {
        enter(); show("El faro")
        let done = button(oneOf: ["Descargado", "Quitar descarga"])
        if !done.exists { see(app.buttons["Descargar"]).tap(); see(done) }
        back()
        open("El faro", chapter: "dos")
        nextPage()
        closeBook()
    }

    // MARK: Without it

    func test2Offline() {
        launch()
        tab("Descargas")
        see(button("El faro")); photo("21-sin-conexion")
        button("El faro").tap()
        see(app.buttons["Continuar"]).tap()
        see(text("del capítulo dos"), 90); still(); photo("22-reabierto")
    }
}

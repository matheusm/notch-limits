import Foundation
import UniformTypeIdentifiers

enum FileAction: String, CaseIterable, Identifiable {
    case plainText, cleanLink, ocr, qr, png, jpeg, compress, gif, videoGIF, mergePDF, zip, unzip, markup, airDrop, eject, download
    case capture, recordScreen, scrollCapture

    var id: Self { self }

    var title: String {
        switch self {
        case .plainText: return tr("Plain-text copy", "Copiar texto simples", "Copiar texto sin formato")
        case .cleanLink: return tr("Clean tracking link", "Limpar link de rastreamento", "Limpiar enlace de seguimiento")
        case .ocr: return tr("Read image text", "Ler texto da imagem", "Leer texto de la imagen")
        case .qr: return tr("Read QR code", "Ler código QR", "Leer código QR")
        case .png: return tr("Convert to PNG", "Converter para PNG", "Convertir a PNG")
        case .jpeg: return tr("Convert to JPEG", "Converter para JPEG", "Convertir a JPEG")
        case .compress: return tr("Compress image", "Comprimir imagem", "Comprimir imagen")
        case .gif: return tr("Export animated GIF", "Exportar GIF animado", "Exportar GIF animado")
        case .videoGIF: return tr("Convert video to GIF", "Converter vídeo para GIF", "Convertir vídeo en GIF")
        case .mergePDF: return tr("Merge PDFs", "Unir PDFs", "Combinar PDF")
        case .zip: return tr("Create ZIP", "Criar ZIP", "Crear ZIP")
        case .unzip: return tr("Extract ZIP", "Extrair ZIP", "Extraer ZIP")
        case .markup: return tr("Open copy for markup", "Abrir cópia para marcação", "Abrir copia para marcación")
        case .airDrop: return tr("Send via AirDrop", "Enviar por AirDrop", "Enviar por AirDrop")
        case .eject: return tr("Eject external drive", "Ejetar unidade externa", "Expulsar unidad externa")
        case .download: return tr("Download HTTPS file", "Baixar arquivo via HTTPS", "Descargar archivo por HTTPS")
        case .capture: return tr("Capture screen region", "Capturar área da tela", "Capturar región de pantalla")
        case .recordScreen: return tr("Record screen", "Gravar tela", "Grabar pantalla")
        case .scrollCapture: return tr("Capture scrolling region", "Capturar área com rolagem", "Capturar región con desplazamiento")
        }
    }

    var needsText: Bool { [.plainText, .cleanLink, .download].contains(self) }
    var capturesScreen: Bool { [.capture, .recordScreen, .scrollCapture].contains(self) }
    var needsFiles: Bool { !needsText && !capturesScreen && self != .eject }
    var multiple: Bool { [.gif, .mergePDF, .zip, .airDrop].contains(self) }

    var hint: String? {
        switch self {
        case .gif:
            return tr(
                "Select 2–5 same-sized images in frame order.",
                "Selecione 2–5 imagens do mesmo tamanho, na ordem.",
                "Selecciona 2–5 imágenes del mismo tamaño en orden."
            )
        case .videoGIF:
            return tr(
                "Exports the first 10 seconds of a MOV, MP4 or M4V video, up to 640 pixels on the long edge.",
                "Exporta os primeiros 10 segundos de um vídeo MOV, MP4 ou M4V, com até 640 pixels no lado maior.",
                "Exporta los primeros 10 segundos de un vídeo MOV, MP4 o M4V, de hasta 640 píxeles en el lado más largo."
            )
        case .mergePDF:
            return tr("Select PDFs in page order.", "Selecione os PDFs na ordem das páginas.", "Selecciona los PDF en orden.")
        case .compress:
            return tr(
                "Exports a smaller JPEG, up to 1920 pixels on the long edge.",
                "Exporta um JPEG menor, com até 1920 pixels no lado maior.",
                "Exporta un JPEG más pequeño, de hasta 1920 píxeles en el lado más largo."
            )
        case .markup:
            return tr(
                "Exports a PNG copy for editing in Preview.",
                "Exporta uma cópia PNG para editar na Pré-Visualização.",
                "Exporta una copia PNG para editar en Vista Previa."
            )
        case .eject:
            return tr(
                "Choose a mounted external drive.",
                "Escolha uma unidade externa montada.",
                "Elige una unidad externa montada."
            )
        case .download:
            return tr(
                "Downloads only the HTTPS address you enter.",
                "Baixa apenas o endereço HTTPS informado.",
                "Descarga solo la dirección HTTPS indicada."
            )
        case .capture:
            return tr(
                "Drag on one display to select a region. Esc cancels.",
                "Arraste em uma tela para selecionar a área. Esc cancela.",
                "Arrastra en una pantalla para seleccionar la región. Esc cancela."
            )
        default: return nil
        }
    }

    func outputName(_ sources: [URL]) -> String? {
        let name = sources.first?.deletingPathExtension().lastPathComponent ?? "Image"
        switch self {
        case .png: return "\(name)-converted.png"
        case .jpeg: return "\(name)-converted.jpg"
        case .compress: return "\(name)-compressed.jpg"
        case .markup: return "\(name)-markup.png"
        case .gif, .videoGIF: return "\(name)-animated.gif"
        case .mergePDF: return "\(name)-merged.pdf"
        case .zip: return "\(name)-archive.zip"
        case .unzip: return "\(name)-extracted"
        default: return nil
        }
    }

    func export(_ sources: [URL], to destination: URL) throws {
        guard let first = sources.first else { throw FileActionError.invalidInput }
        try sources.forEach(FileActions.checkRegularFile)
        switch self {
        case .png, .markup: try FileActions.save(FileActions.imageData([first], type: .png), to: destination)
        case .jpeg: try FileActions.save(FileActions.imageData([first], type: .jpeg), to: destination)
        case .compress:
            let compressed = try FileActions.imageData([first], type: .jpeg, quality: 0.65, maxDimension: 1920)
            let originalSize = try first.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard compressed.count < originalSize else { throw FileActionError.noSavings }
            try FileActions.save(compressed, to: destination)
        case .gif: try FileActions.save(FileActions.imageData(sources, type: .gif, maxDimension: 1920), to: destination)
        case .mergePDF: try FileActions.save(FileActions.mergePDFs(sources), to: destination)
        case .zip: try FileActions.createZIP(sources, at: destination)
        case .unzip: try FileActions.extractZIP(first, to: destination)
        default: throw FileActionError.invalidInput
        }
    }
}

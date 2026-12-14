import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import Vision

struct ImageImportView: View {
    @Environment(Store.self) private var store
    @Environment(\.cadenceTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cadenceReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    let onImport: (String) -> Void
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var chooseFile = false
    @State private var cameraOpen = false
    @State private var cameraDenied = false
    @State private var showCropControls = false
    @State private var crop = CGRect(x: 0, y: 0, width: 1, height: 1)
    @State private var dragStart: CGPoint?
    @State private var instruction = ""
    @State private var result = ""
    @State private var feedback: String?
    @State private var error: String?
    @State private var job: Task<Void, Never>?
    @State private var loadTask: Task<Void, Never>?
    @State private var recognizeID = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    CadenceCard(padding: 15, cornerRadius: 18) {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                Task { @MainActor in
                                    if await AVCaptureDevice.requestAccess(for: .video) { cameraOpen = true }
                                    else { cameraDenied = true }
                                }
                            } label: {
                                Label("拍照取字", systemImage: "camera")
                                    .font(.headline).frame(maxWidth: .infinity, minHeight: 46)
                                    .foregroundStyle(theme.tint).background(theme.tintSoft, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .accessibilityIdentifier("image.camera")
                        }
                        HStack(spacing: 10) {
                            PhotosPicker(selection: $photo, matching: .images) {
                                Label("相册", systemImage: "photo.on.rectangle")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.tint)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(theme.tintSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.95))

                            Button {
                                store.playHaptic(.press)
                                chooseFile = true
                            } label: {
                                Label("文件", systemImage: "folder")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(CadencePressStyle(scale: 0.95))

                            PasteButton(supportedContentTypes: [.image]) { items in
                                guard let item = items.first else { return }
                                _ = item.loadObject(ofClass: UIImage.self) { object, _ in
                                    Task.detached(priority: .userInitiated) {
                                        let jpeg = (object as? UIImage)?.jpegData(compressionQuality: 0.9)
                                        await MainActor.run {
                                            if let jpeg { load(jpeg) }
                                            else {
                                                error = "剪贴板里没有可读取的图片。"
                                                store.playHaptic(.warning)
                                            }
                                        }
                                    }
                                }
                            }
                            .labelStyle(.titleAndIcon)
                            .buttonBorderShape(.capsule)
                            .tint(theme.solidButton)
                        }
                    }
                    .disabled(job != nil)

                    if let image, result.isEmpty {
                        CadenceCard(padding: 15, cornerRadius: 18) {
                            if crop != CGRect(x: 0, y: 0, width: 1, height: 1) {
                                HStack {
                                    Spacer()
                                    Button("还原整图") {
                                        store.playHaptic(.soft)
                                        CadenceMotion.run(CadenceMotion.snappy, reduced: reduceMotion) {
                                            crop = CGRect(x: 0, y: 0, width: 1, height: 1)
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(CadencePressStyle(scale: 0.95))
                                }
                            }
                            preview(image)
                            CadenceAccordion(isExpanded: $showCropControls) {
                                Text("调整裁剪范围")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                            } content: {
                                cropControls
                            }
                        }
                        .cadenceHalo(busy: job != nil, cornerRadius: 18, spread: 12)
                        .overlay {
                            CadenceLuminousBorder(active: false, busy: job != nil, cornerRadius: 18)
                        }
                        .disabled(job != nil)

                        CadenceCard(padding: 15, cornerRadius: 18) {
                            if job != nil {
                                CadenceActionMorphBar(
                                    title: "识别中…",
                                    busy: true,
                                    busyStages: ["识别中…", "整理中…"],
                                    action: {},
                                    cancel: { job?.cancel() }
                                )
                            } else {
                                StudyAction(title: "离线识别", icon: "text.viewfinder", luminous: false) {
                                    recognize(online: false)
                                }
                                if store.aiAllowed {
                                    TextField("识别要求（可选）", text: $instruction, axis: .vertical)
                                        .font(.subheadline)
                                        .padding(10)
                                        .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    StudyAction(title: "在线识别", icon: "sparkles", luminous: true) {
                                        recognize(online: true)
                                    }
                                }
                            }
                        }
                    }

                    if !result.isEmpty {
                        CadenceCard(padding: 15, cornerRadius: 18) {
                            HStack {
                                Spacer()
                                Button("重新识别") {
                                    store.playHaptic(.soft)
                                    CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                                        result = ""
                                        feedback = nil
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(CadencePressStyle(scale: 0.95))
                            }
                            TextEditor(text: $result)
                                .font(.system(.body, design: .serif))
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 180)
                                .padding(8)
                                .background(theme.subtleCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityLabel("识别结果")
                            if let feedback {
                                Text(feedback).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .cadenceFocusReveal(trigger: result.isEmpty)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    }

                    if let error {
                        CadenceCard(padding: 14, cornerRadius: 16) {
                            InlineError(message: error)
                        }
                    } else if result.isEmpty, let feedback {
                        Text(feedback)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background {
                CadenceAmbientBackground(active: image != nil, busy: job != nil, visible: true)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("图片取字")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        store.playHaptic(.soft)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("使用文字") {
                        store.playHaptic(.copy)
                        onImport(Grammar.clean(result))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(Grammar.clean(result).isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("收起键盘") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .fullScreenCover(isPresented: $cameraOpen) {
                StudyCamera { captured in
                    cameraOpen = false
                    if let captured { load(captured.jpegData(compressionQuality: 0.94)) }
                }.ignoresSafeArea()
            }
            .alert("未获得相机权限", isPresented: $cameraDenied) {
                Button("取消", role: .cancel) {}
                Button("打开设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } message: { Text("可以改用相册或文件，也可以在系统设置中允许使用相机。") }
            .task(id: photo) {
                guard let picked = photo else { return }
                defer {
                    if self.photo == picked {
                        self.photo = nil
                    }
                }
                do {
                    let data = try await picked.loadTransferable(type: Data.self)
                    try Task.checkCancellation()
                    load(data)
                } catch is CancellationError {} catch {
                    self.error = "无法读取所选照片。"
                    store.playHaptic(.warning)
                }
            }
            .fileImporter(isPresented: $chooseFile, allowedContentTypes: [.image]) { response in
                do {
                    let url = try response.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    load(try Data(contentsOf: url))
                } catch {
                    self.error = "无法读取所选文件。"
                    store.playHaptic(.warning)
                }
            }
            .onDisappear {
                job?.cancel()
                loadTask?.cancel()
                store.endThinkingHaptics()
            }
        }
    }

    private func preview(_ image: UIImage) -> some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / image.size.width, geometry.size.height / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let rect = CGRect(
                x: size.width * crop.minX,
                y: size.height * crop.minY,
                width: size.width * crop.width,
                height: size.height * crop.height
            )
            Image(uiImage: image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .overlay {
                    Canvas { ctx, canvasSize in
                        var mask = Path(CGRect(origin: .zero, size: canvasSize))
                        mask.addRect(rect)
                        ctx.fill(mask, with: .color(.black.opacity(0.34)), style: FillStyle(eoFill: true))
                    }
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .top) {
                        if job != nil && !reduceMotion && scenePhase == .active {
                            let tail = min(44, rect.height * 0.35)
                            let c = theme.spectrumColors
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, c[0].opacity(0.14), c[1].opacity(0.28), c[2].opacity(0.42)],
                                               startPoint: .top, endPoint: .bottom)
                                    .frame(height: tail)
                                Rectangle().fill(theme.linearGradient()).frame(height: 2)
                            }
                            .phaseAnimator([false, true]) { beam, atBottom in
                                beam.offset(y: (atBottom ? max(0, rect.height - 2) : 0) - tail)
                            } animation: { _ in .easeInOut(duration: 1.25) }
                            .frame(width: rect.width, height: rect.height, alignment: .top)
                            .clipped()
                        }
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(job != nil ? AnyShapeStyle(theme.linearGradient()) : AnyShapeStyle(Color.cadenceMarker), lineWidth: 2)
                    }
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                    .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 6).onChanged { value in
                    if dragStart == nil {
                        dragStart = value.startLocation
                        store.playHaptic(.selection)
                    }
                    guard let dragStart else { return }
                    let first = unitPoint(dragStart, in: size)
                    let last = unitPoint(value.location, in: size)
                    if abs(first.x - last.x) >= 0.04, abs(first.y - last.y) >= 0.04 {
                        crop = CGRect(
                            x: min(first.x, last.x), y: min(first.y, last.y),
                            width: abs(first.x - last.x), height: abs(first.y - last.y)
                        )
                    }
                }.onEnded { _ in
                    dragStart = nil
                    store.playHaptic(.soft)
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("待识别图片")
        }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var cropControls: some View {
        VStack(alignment: .leading) {
            Stepper("上边距 \(Int(crop.minY * 100))%", value: margin(\.minY, horizontal: false, leading: true), in: 0...95, step: 5)
            Stepper("下边距 \(Int((1 - crop.maxY) * 100))%", value: margin(\.maxY, horizontal: false, leading: false), in: 0...95, step: 5)
            Stepper("左边距 \(Int(crop.minX * 100))%", value: margin(\.minX, horizontal: true, leading: true), in: 0...95, step: 5)
            Stepper("右边距 \(Int((1 - crop.maxX) * 100))%", value: margin(\.maxX, horizontal: true, leading: false), in: 0...95, step: 5)
        }
    }

    private func margin(_ edge: KeyPath<CGRect, CGFloat>, horizontal: Bool, leading: Bool) -> Binding<Int> {
        Binding { Int(((leading ? crop[keyPath: edge] : 1 - crop[keyPath: edge]) * 100).rounded()) } set: { percent in
            store.playHaptic(.selection)
            let limit = CGFloat(percent) / 100
            var start = horizontal ? crop.minX : crop.minY
            var end = horizontal ? crop.maxX : crop.maxY
            if leading { start = min(end - 0.04, limit) }
            else { end = max(start + 0.04, 1 - limit) }
            if horizontal {
                crop.origin.x = start
                crop.size.width = end - start
            } else {
                crop.origin.y = start
                crop.size.height = end - start
            }
        }
    }

    private func unitPoint(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: max(0, min(1, point.x / size.width)), y: max(0, min(1, point.y / size.height)))
    }

    private func load(_ data: Data?) {
        guard let data else {
            error = "无法打开图片，请重新选择。"
            store.playHaptic(.warning)
            return
        }
        loadTask?.cancel()
        loadTask = Task {
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                autoreleasepool {
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                          let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                              kCGImageSourceCreateThumbnailFromImageAlways: true,
                              kCGImageSourceCreateThumbnailWithTransform: true,
                              kCGImageSourceThumbnailMaxPixelSize: 2000,
                          ] as CFDictionary) else {
                        return nil
                    }
                    return UIImage(cgImage: upright)
                }
            }.value
            guard !Task.isCancelled else { return }
            guard let decoded else {
                error = "无法打开图片，请重新选择。"
                store.playHaptic(.warning)
                return
            }
            CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) {
                image = decoded
                crop = CGRect(x: 0, y: 0, width: 1, height: 1)
                result = ""
                feedback = nil
                error = nil
            }
            store.playHaptic(.press)
        }
    }

    private func recognize(online: Bool) {
        guard job == nil, let source = image?.cgImage else { return }
        let cropRect = crop
        let prompt = String(instruction.prefix(500))
        let modelRev = store.modelRevision
        recognizeID &+= 1
        let reqID = recognizeID
        error = nil
        feedback = nil
        store.playHaptic(.submit)
        if online { store.beginThinkingHaptics() }
        job = Task {
            defer {
                if recognizeID == reqID {
                    store.endThinkingHaptics()
                    job = nil
                }
            }
            do {
                let encodedJPEG: Data? = await Task.detached(priority: .userInitiated) {
                    autoreleasepool {
                        let bounds = CGRect(x: 0, y: 0, width: source.width, height: source.height)
                        let pixels = CGRect(
                            x: cropRect.minX * CGFloat(source.width),
                            y: cropRect.minY * CGFloat(source.height),
                            width: cropRect.width * CGFloat(source.width),
                            height: cropRect.height * CGFloat(source.height)
                        ).integral.intersection(bounds)
                        guard !pixels.isNull, pixels.width >= 2, pixels.height >= 2,
                              let region = source.cropping(to: pixels) else { return nil }
                        return UIImage(cgImage: region).jpegData(compressionQuality: 0.84)
                    }
                }.value
                try Task.checkCancellation()
                guard let jpeg = encodedJPEG else {
                    if recognizeID == reqID {
                        error = "无法读取选区，请调整裁剪范围后重试。"
                        store.playHaptic(.warning)
                    }
                    return
                }
                var text: String
                if online {
                    do {
                        let settings = try store.aiSettings()
                        let value: Client.ImageText = try await store.client.extractImage(
                            "data:image/jpeg;base64," + jpeg.base64EncodedString(),
                            instruction: prompt, using: settings
                        )
                        guard store.modelRevision == modelRev, store.aiAllowed else { return }
                        text = value.text
                        feedback = nil
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        try Task.checkCancellation()
                        text = try await Self.vision(jpeg)
                        feedback = "在线识别失败，已切换为离线识别。"
                    }
                } else {
                    text = try await Self.vision(jpeg)
                    feedback = nil
                }
                try Task.checkCancellation()
                guard recognizeID == reqID else { return }
                guard text.range(of: "[A-Za-z]", options: .regularExpression) != nil else {
                    feedback = nil
                    error = "未识别出清晰的英文。请调整选区或换一张图片。"
                    store.playHaptic(.warning)
                    return
                }
                CadenceMotion.run(CadenceMotion.morph, reduced: reduceMotion) { result = text }
                store.playHaptic(.arrive(3))
            } catch is CancellationError {
                if recognizeID == reqID {
                    feedback = "已取消识别。"
                    store.playHaptic(.soft)
                }
            } catch {
                guard recognizeID == reqID else { return }
                self.error = "图片识别失败，请换一张清晰的图片。"
                store.playHaptic(.error)
            }
        }
    }

    nonisolated private static func vision(_ jpeg: Data) async throws -> String {
        let task = Task.detached(priority: .userInitiated) {
            try autoreleasepool {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["en-US"]
                request.usesLanguageCorrection = true
                try VNImageRequestHandler(data: jpeg).perform([request])
                return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            }
        }
        return try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
    }
}

private struct StudyCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    @MainActor final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void
        init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}

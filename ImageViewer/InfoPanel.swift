import SwiftUI

// 悬浮的信息卡：贴在右上角，不再占一列，随开随关

struct InfoPanel: View {
    let info: ImageInfo?
    let fallbackName: String?

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("图片信息")
                Spacer()
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.primary.opacity(0.7))
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            if let info {
                ScrollView {
                    VStack(alignment: .leading, spacing: 11) {
                        field("文件名", info.url.lastPathComponent)
                        field("像素尺寸", info.dimensionText)
                        field("文件大小", info.sizeText)
                        field("格式", info.format)
                        field("色彩模式", info.colorModel)
                        field("位深", info.depth)
                        field("分辨率", info.dpi)
                        field("修改时间", info.modifiedText)
                    }
                    .padding(14)
                }
                .frame(maxHeight: 420)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundStyle(.primary.opacity(0.25))
                    Text(fallbackName ?? "未选择图片")
                        .font(.system(size: 11))
                        .foregroundStyle(.primary.opacity(0.45))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity)
                .padding(22)
            }
        }
        .frame(width: 250)
        .glassSurface(shape)
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.primary.opacity(0.4))
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.9))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

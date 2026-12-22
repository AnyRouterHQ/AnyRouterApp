import Foundation

/// The parts a bot's face is put together from. All drawn by us, in a square of 100 by 100 points.
/// The raw values are stored with a bot and sent to AnyRouter: never rename one.
enum AvatarBody: String, CaseIterable, Identifiable, Sendable {
    case round, block, tile, hive, plus, peak
    case arch, dome, pill, tower, drop, leaf
    case cloud, bloom, spark, cog, shield, ribbon
    case house, bubble, sign, ticket, puzzle, crown

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// Dark enough for white eyes: at least 3.9 to 1, checked in `AvatarLogicTests`.
enum AvatarColor: String, CaseIterable, Identifiable, Sendable {
    case violet, blue, teal, green, orange
    case red, pink, indigo, brown, graphite

    var id: Self { self }
    var title: String { rawValue.capitalized }

    /// RGB in light and in dark mode.
    var values: (light: UInt32, dark: UInt32) {
        switch self {
        case .violet: (0x7A3BE0, 0x9360F0)
        case .blue: (0x0062C4, 0x1F7FE6)
        case .teal: (0x0A6E7C, 0x128B9B)
        case .green: (0x1B7032, 0x2B8C46)
        case .orange: (0xB34700, 0xC95D0C)
        case .red: (0xB3261E, 0xD9453B)
        case .pink: (0xA8326E, 0xC94F8C)
        case .indigo: (0x4C51BF, 0x6F75E6)
        case .brown: (0x7D4F2C, 0x9C6B42)
        case .graphite: (0x48484A, 0x77777C)
        }
    }
}

enum AvatarEyes: String, CaseIterable, Identifiable, Sendable {
    case tall, round, wide, square

    var id: Self { self }
    var title: String { rawValue.capitalized }

    /// Half the width, the height and the corner of one eye.
    var size: (halfWidth: CGFloat, height: CGFloat, corner: CGFloat) {
        switch self {
        case .tall: (5.4, 17, 5.4)
        case .round: (6.6, 13.2, 6.6)
        case .wide: (8, 9.5, 4.75)
        case .square: (5.8, 12.5, 3)
        }
    }
}

/// Where the eyes sit in a body: their middle, half the distance between them, and their scale.
struct AvatarEyePlace: Sendable {
    var x: CGFloat
    var y: CGFloat
    var apart: CGFloat
    var scale: CGFloat = 1
}

extension AvatarBody {
    var eyePlace: AvatarEyePlace {
        switch self {
        case .round: AvatarEyePlace(x: 50, y: 47, apart: 13)
        case .block: AvatarEyePlace(x: 50, y: 46, apart: 14)
        case .tile: AvatarEyePlace(x: 50, y: 49, apart: 12)
        case .hive: AvatarEyePlace(x: 50, y: 48, apart: 13)
        case .plus: AvatarEyePlace(x: 50, y: 49, apart: 15)
        case .peak: AvatarEyePlace(x: 50, y: 65, apart: 12, scale: 0.95)
        case .arch: AvatarEyePlace(x: 50, y: 49, apart: 13)
        case .dome: AvatarEyePlace(x: 50, y: 56, apart: 14)
        case .pill: AvatarEyePlace(x: 50, y: 50, apart: 14)
        case .tower: AvatarEyePlace(x: 50, y: 38, apart: 10)
        case .drop: AvatarEyePlace(x: 50, y: 60, apart: 13)
        case .leaf: AvatarEyePlace(x: 50, y: 49, apart: 13)
        case .cloud: AvatarEyePlace(x: 50, y: 56, apart: 13)
        case .bloom: AvatarEyePlace(x: 50, y: 50, apart: 12)
        case .spark: AvatarEyePlace(x: 50, y: 49, apart: 10, scale: 0.86)
        case .cog: AvatarEyePlace(x: 50, y: 49, apart: 13)
        case .shield: AvatarEyePlace(x: 50, y: 46, apart: 14)
        case .ribbon: AvatarEyePlace(x: 50, y: 39, apart: 13)
        case .house: AvatarEyePlace(x: 50, y: 60, apart: 13)
        case .bubble: AvatarEyePlace(x: 50, y: 42, apart: 14)
        case .sign: AvatarEyePlace(x: 43, y: 50, apart: 13)
        case .ticket: AvatarEyePlace(x: 50, y: 50, apart: 13)
        case .puzzle: AvatarEyePlace(x: 44, y: 61, apart: 13)
        case .crown: AvatarEyePlace(x: 50, y: 63, apart: 13)
        }
    }

    /// The outline in the text form of `Path`: coordinates first, then m(ove), l(ine), c(urve) or h (close).
    var outline: String {
        switch self {
        case .round:
            "50 7 m 73.75 7 93 26.25 93 50 c 93 73.75 73.75 93 50 93 c 26.25 93 7 73.75 7 50 c 7 26.25 26.25 7 50 7 c h"
        case .block:
            "10 37 m 10 19 19 10 37 10 c 63 10 l 81 10 90 19 90 37 c 90 63 l 90 81 81 90 63 90 c 37 90 l 19 90 10 81 10 63 c h"
        case .tile:
            "36.6 15.4 m 45.53 6.47 54.47 6.47 63.4 15.4 c 84.6 36.6 l 93.53 45.53 93.53 54.47 84.6 63.4 c 63.4 84.6 l 54.47 93.53 45.53 93.53 36.6 84.6 c 15.4 63.4 l 6.47 54.47 6.47 45.53 15.4 36.6 c h"
        case .hive:
            "36 11.8 m 45.33 6.6 54.67 6.6 64 11.8 c 77 19.2 l 86.33 24.4 91 32.33 91 43 c 91 57 l 91 67.67 86.33 75.6 77 80.8 c 64 88.2 l 54.67 93.4 45.33 93.4 36 88.2 c 23 80.8 l 13.67 75.6 9 67.67 9 57 c 9 43 l 9 32.33 13.67 24.4 23 19.2 c h"
        case .plus:
            "32 19.5 m 32 11.17 37 7 47 7 c 53 7 l 63 7 68 11.17 68 19.5 c 68 24 l 68 29.33 70.67 32 76 32 c 80.5 32 l 88.83 32 93 37 93 47 c 93 53 l 93 63 88.83 68 80.5 68 c 76 68 l 70.67 68 68 70.67 68 76 c 68 80.5 l 68 88.83 63 93 53 93 c 47 93 l 37 93 32 88.83 32 80.5 c 32 76 l 32 70.67 29.33 68 24 68 c 19.5 68 l 11.17 68 7 63 7 53 c 7 47 l 7 37 11.17 32 19.5 32 c 24 32 l 29.33 32 32 29.33 32 24 c h"
        case .peak:
            "38.7 23.2 m 46.23 9.07 53.77 9.07 61.3 23.2 c 87.6 72.4 l 93.87 84.13 90.33 90 77 90 c 23 90 l 9.67 90 6.13 84.13 12.4 72.4 c h"
        case .arch:
            "12 92 m 12 48 l 12 25.36 29.01 7 50 7 c 70.99 7 88 25.36 88 48 c 88 92 l 88 93.33 87.33 94 86 94 c 14 94 l 12.67 94 12 93.33 12 92 c h"
        case .dome:
            "4 72 m 4 45.49 24.59 24 50 24 c 75.41 24 96 45.49 96 72 c 96 78.67 92.67 82 86 82 c 14 82 l 7.33 82 4 78.67 4 72 c h"
        case .pill:
            "27 25 m 73 25 l 86.81 25 98 36.19 98 50 c 98 63.81 86.81 75 73 75 c 27 75 l 13.19 75 2 63.81 2 50 c 2 36.19 13.19 25 27 25 c h"
        case .tower:
            "25 31 m 25 17.19 36.19 6 50 6 c 63.81 6 75 17.19 75 31 c 75 69 l 75 82.81 63.81 94 50 94 c 36.19 94 25 82.81 25 69 c h"
        case .drop:
            "50 3 m 57 15 86 37 86 60 c 86 79.33 69.88 95 50 95 c 30.12 95 14 79.33 14 60 c 14 37 43 15 50 3 c h"
        case .leaf:
            "12 90 m 10 90 9 89 9 87 c 9 50 l 9 27.36 27.36 9 50 9 c 88 9 l 90 9 91 10 91 12 c 91 49 l 91 71.64 72.64 90 50 90 c h"
        case .cloud:
            "26 80 m 16.39 79.45 8.53 72.13 7.31 62.58 c 6.08 53.03 11.84 43.96 21 41 c 21.28 30.85 27.91 21.97 37.56 18.83 c 47.21 15.69 57.8 18.96 64 27 c 72.65 28.28 79.71 34.56 82 43 c 90.66 45.88 96.05 54.52 94.83 63.57 c 93.6 72.62 86.12 79.52 77 80 c h"
        case .bloom:
            "29.3 21.5 m 31.02 11.41 39.77 4.04 50 4.04 c 60.23 4.04 68.98 11.41 70.7 21.5 c 80.85 19.98 90.61 26.02 93.78 35.78 c 96.96 45.54 92.61 56.17 83.5 60.9 c 88 70.07 85.25 81.15 76.98 87.15 c 68.71 93.15 57.32 92.33 50 85.2 c 42.68 92.33 31.29 93.15 23.02 87.15 c 14.75 81.15 12 70.07 16.5 60.9 c 7.39 56.17 3.04 45.54 6.22 35.78 c 9.39 26.02 19.15 19.98 29.3 21.5 c h"
        case .spark:
            "50 2 m 53.33 2 55.67 4.67 57 10 c 61 30 70 39 90 43 c 95.33 44.33 98 46.67 98 50 c 98 53.33 95.33 55.67 90 57 c 70 61 61 70 57 90 c 55.67 95.33 53.33 98 50 98 c 46.67 98 44.33 95.33 43 90 c 39 70 30 61 10 57 c 4.67 55.67 2 53.33 2 50 c 2 46.67 4.67 44.33 10 43 c 30 39 39 30 43 10 c 44.33 4.67 46.67 2 50 2 c h"
        case .cog:
            "43.6 8.3 m 47.87 4.1 52.13 4.1 56.4 8.3 c 57.7 9.5 l 62.03 13.7 67.2 15.83 73.2 15.9 c 74.9 15.9 l 80.9 16.03 83.97 19.1 84.1 25.1 c 84.1 26.8 l 84.17 32.8 86.3 37.97 90.5 42.3 c 91.7 43.6 l 95.9 47.87 95.9 52.13 91.7 56.4 c 90.5 57.7 l 86.3 62.03 84.17 67.2 84.1 73.2 c 84.1 74.9 l 83.97 80.9 80.9 83.97 74.9 84.1 c 73.2 84.1 l 67.2 84.17 62.03 86.3 57.7 90.5 c 56.4 91.7 l 52.13 95.9 47.87 95.9 43.6 91.7 c 42.3 90.5 l 37.97 86.3 32.8 84.17 26.8 84.1 c 25.1 84.1 l 19.1 83.97 16.03 80.9 15.9 74.9 c 15.9 73.2 l 15.83 67.2 13.7 62.03 9.5 57.7 c 8.3 56.4 l 4.1 52.13 4.1 47.87 8.3 43.6 c 9.5 42.3 l 13.7 37.97 15.83 32.8 15.9 26.8 c 15.9 25.1 l 16.03 19.1 19.1 16.03 25.1 15.9 c 26.8 15.9 l 32.8 15.83 37.97 13.7 42.3 9.5 c h"
        case .shield:
            "50 5 m 52 5 54.33 6 57 8 c 66 14 76 17 86 18 c 88.67 18.67 90 20.67 90 24 c 90 48 l 90 72 72 87 53 95 c 51 95.67 49 95.67 47 95 c 28 87 10 72 10 48 c 10 24 l 10 20.67 11.33 18.67 14 18 c 24 17 34 14 43 8 c 45.67 6 48 5 50 5 c h"
        case .ribbon:
            "18 22 m 18 11.33 23.33 6 34 6 c 66 6 l 76.67 6 82 11.33 82 22 c 82 88 l 82 92.67 80.07 93.67 76.2 91 c 56.6 77.5 l 52.2 74.5 47.8 74.5 43.4 77.5 c 23.8 91 l 19.93 93.67 18 92.67 18 88 c h"
        case .house:
            "39.5 13.3 m 46.5 7.1 53.5 7.1 60.5 13.3 c 87.3 37 l 91.77 41 92 43.5 88 44.5 c 84.9 45.3 l 82.97 45.77 82 47 82 49 c 82 80 l 82 88.67 77.67 93 69 93 c 31 93 l 22.33 93 18 88.67 18 80 c 18 49 l 18 47 17.03 45.77 15.1 45.3 c 12 44.5 l 8 43.5 8.23 41 12.7 37 c h"
        case .bubble:
            "34 12 m 66 12 l 81.46 12 94 24.54 94 40 c 94 44 l 94 59.46 81.46 72 66 72 c 48 72 l 28 90 l 24.67 92.67 23 92 23 88 c 23 70 l 12.6 65.56 5.9 55.3 6 44 c 6 40 l 6 24.54 18.54 12 34 12 c h"
        case .sign:
            "6 36 m 6 25.33 11.33 20 22 20 c 52 20 l 61.33 20 69.37 23.23 76.1 29.7 c 88.4 41.7 l 94.13 47.23 94.13 52.77 88.4 58.3 c 76.1 70.3 l 69.37 76.77 61.33 80 52 80 c 22 80 l 11.33 80 6 74.67 6 64 c h"
        case .ticket:
            "16 20 m 84 20 l 91.33 20 95 23.67 95 31 c 95 38 l 95 39.33 94.33 40 93 40 c 87.48 40 83 44.48 83 50 c 83 55.52 87.48 60 93 60 c 94.33 60 95 60.67 95 62 c 95 69 l 95 76.33 91.33 80 84 80 c 16 80 l 8.67 80 5 76.33 5 69 c 5 62 l 5 60.67 5.67 60 7 60 c 12.52 60 17 55.52 17 50 c 17 44.48 12.52 40 7 40 c 5.67 40 5 39.33 5 38 c 5 31 l 5 23.67 8.67 20 16 20 c h"
        case .puzzle:
            "17 29 m 36 29 l 38 29 38.67 28 38 26 c 35.73 20.56 37.41 14.28 42.08 10.69 c 46.75 7.1 53.25 7.1 57.92 10.69 c 62.59 14.28 64.27 20.56 62 26 c 61.33 28 62 29 64 29 c 72 29 l 78.67 29 82 32.33 82 39 c 82 47 l 82 49 83 49.67 85 49 c 89.91 47.54 95.21 49.35 98.19 53.53 c 101.17 57.7 101.17 63.3 98.19 67.47 c 95.21 71.65 89.91 73.46 85 72 c 83 71.33 82 72 82 74 c 82 83 l 82 89.67 78.67 93 72 93 c 17 93 l 10.33 93 7 89.67 7 83 c 7 39 l 7 32.33 10.33 29 17 29 c h"
        case .crown:
            "8.6 26 m 8.2 20.67 9.97 19.8 13.9 23.4 c 26.6 35 l 29.53 37.67 32.03 37.3 34.1 33.9 c 45.3 15.7 l 48.43 10.57 51.57 10.57 54.7 15.7 c 65.9 33.9 l 67.97 37.3 70.47 37.67 73.4 35 c 86.1 23.4 l 90.03 19.8 91.8 20.67 91.4 26 c 88.1 73 l 87.37 83 82 88 72 88 c 28 88 l 18 88 12.63 83 11.9 73 c h"
        }
    }
}

# NSYSU Mobile 玻璃樣式設計分析

在專案的 `liquid_glass`（液態玻璃）佈局模式下，主要使用了兩種不同的技術來達成玻璃質感。以下是這兩種樣式的詳細對照與分析，以協助開發者在合適的場景選擇正確的元件。

---

## 1. 樣式比較表

| 特性 / 指標 | AdaptiveGlass (著色器渲染) | glassCardDecoration (純 Container 裝飾) |
| :--- | :--- | :--- |
| **底層技術** | Flutter Shaders (著色器自訂渲染) | 原生 Flutter `BoxDecoration` 與半透明色彩 |
| **光學效果** | 支援真實的玻璃反射（Specular Highlight）、色散（Chromatic Aberration）、厚度折射（Refraction）與背景模糊。 | 僅使用半透明背景（單色）與細緻白色邊框（模擬高光邊緣），無光學折射。 |
| **效能開銷** | **較高**。需要在每一幀即時計算光學折射與扭曲。 | **極低**。與一般 Container 渲染無異，完全不影響滑動流暢度。 |
| **適用場景** | 數量少、靜止的固定元件。<br>例如：主頁面選單、底部導覽列、AppBar 按鈕。 | 需要大量重複出現、滾動列表中的卡片。<br>例如：歷年成績課程列表、課表卡片。 |
| **模糊度 (Blur)** | 可自由設定高低（例如 0 到 30+ 像素）。 | 無法在容器內部產生背景模糊效果。 |

---

## 2. 深入了解樣式細節

### A. AdaptiveGlass (著色器)
`AdaptiveGlass` 來自 `liquid_glass_widgets` 套件，專為展現最極致的 UI 視覺效果而設計。它不僅僅是半透明，還能模擬光線穿過厚玻璃時產生的物理現象：
* **折射與扭曲 (Refraction)**：當它移過文字或圖示上方時，下方的文字會產生折射放大、扭曲的效果，使元件動態看起來非常靈活。
* **高光 (Specular highlight)**：會根據光源方向在邊角產生白色的反光，增強 3D 質感。
* **物理邊界**：通過 `LiquidRoundedSuperellipse` 實現超橢圓圓角，比一般的圓角更加平滑。

### B. glassCardDecoration (Container 容器)
定義於 [glass_card.dart](file:///d:/NSYSU_APP/NSYSU_moblie/lib/widgets/glass/glass_card.dart)。它是為了**效能優化**而設計的折衷方案：
* **半透明背景**：在深色模式下使用極低透明度的白色 (`white.withOpacity(0.04)`)，淺色模式下使用 (`white.withOpacity(0.45)`)，既能透出背景的 Aurora 漸層，又維持文字的高對比可讀性。
* **高光細邊框**：使用極細的白色半透明邊框（深色 `0.08`，淺色 `0.35`）來模擬玻璃邊緣的物理反光。
* **設計一致性**：雖然沒有複雜的物理折射，但在視覺色調與圓角上與 `AdaptiveGlass` 保持高度一致。

---

## 3. 本次調整說明

為了確保歷年成績查詢頁面在滾動時的極致順暢度，並符合「半透明」且「不使用重度毛玻璃」的簡潔視覺需求，我們已將該頁面的控制區域（AppBar 按鈕、下拉選單容器、學期統計卡片）全面改用與下方課程卡片一致的 **`glassCardDecoration`** 風格。這樣能維持風格的純粹統一，且不會帶來額外的 Shader 渲染負擔。

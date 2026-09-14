import os
import subprocess
import time
import sys

def prompt_choice(question, options):
    print("=" * 40)
    print(question)
    for i, opt in enumerate(options, 1):
        print(f"  {i}. {opt}")
    while True:
        try:
            choice = int(input("👉 請輸入選項數字: "))
            if 1 <= choice <= len(options):
                return choice
            print("❌ 無效的選項，請重試。")
        except ValueError:
            print("❌ 請輸入數字。")

def main():
    # 切換到腳本所在的目錄 (DatingApp 根目錄)
    script_dir = os.path.dirname(os.path.abspath(__file__))
    os.chdir(script_dir)

    print("🚀 測試小工具啟動 🚀\n")
    
    # 尋找 flutter 指令的路徑
    flutter_cmd = "flutter"
    if os.path.exists("/home/sunny/flutter/bin/flutter"):
        flutter_cmd = "/home/sunny/flutter/bin/flutter"

    mode = prompt_choice("選擇啟動模式：", [
        "啟動兩個視窗 (1號&2號直接開，無 Hot Reload)",
        "只啟動 2 號視窗 (1號請自己從 IDE 啟動來使用 Hot Reload)",
        "編譯並開啟 1 號視窗 (自動 build linux 並使用預設本地資料庫)"
    ])
    
    if mode == 3:
        build = 1  # 強制重新編譯
    else:
        build = prompt_choice("\n啟動前是否需要重新編譯？", [
            "是 (執行 flutter build linux)",
            "否 (直接使用現有編譯檔)"
        ])
    
    if build == 1:
        print("\n⏳ 正在重新編譯 Linux 應用程式，請稍候...")
        try:
            subprocess.run(
                [
                    flutter_cmd,
                    "build",
                    "linux",
                    # Owner JWTs are intentionally sent only to this HTTPS origin.
                    # A localhost override breaks Pi authentication even after login.
                    "--dart-define=MATCHMAKER_API_URL=https://service.misproject.us.ci/",
                ],
                check=True,
            )
            print("✅ 編譯完成！\n")
        except subprocess.CalledProcessError:
            print("❌ 編譯失敗，請檢查程式碼。")
            sys.exit(1)
        except FileNotFoundError:
            print(f"❌ 找不到 {flutter_cmd} 指令，請確定您的環境變數設定正確。")
            sys.exit(1)
            
    # Release mode 的執行檔預設路徑
    binary_path = "./build/linux/x64/release/bundle/dating_app"
    
    if not os.path.exists(binary_path):
        print(f"\n❌ 找不到執行檔: {binary_path}")
        print("您可能尚未跑過 'flutter build linux' 或編譯失敗。")
        sys.exit(1)

    print("\n啟動中...")
    
    # 設定 2號視窗專用的環境變數
    env_2 = os.environ.copy()
    env_2["XDG_DATA_HOME"] = "/tmp/dating_app_test2/data"
    env_2["XDG_CONFIG_HOME"] = "/tmp/dating_app_test2/config"

    processes = []
    
    if mode == 1 or mode == 3:
        print("🟢 啟動 1 號視窗 (使用預設本地資料庫)...")
        # 直接使用預設環境變數
        p1 = subprocess.Popen([binary_path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        processes.append(p1)
        if mode == 1:
            time.sleep(1) # 稍微間隔一下避免視窗同時彈出太亂
        
    if mode == 1 or mode == 2:
        print("🔵 啟動 2 號視窗 (使用 /tmp 獨立暫存資料夾)...")
        p2 = subprocess.Popen([binary_path], env=env_2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        processes.append(p2)
    
    print("\n✅ 所有視窗已啟動！(如果關閉此終端機，視窗也會關閉)")
    print("👉 若要關閉所有視窗，請按 Ctrl+C")
    
    try:
         for p in processes:
             p.wait()
    except KeyboardInterrupt:
         print("\n🛑 正在自動關閉視窗...")
         for p in processes:
             if p.poll() is None:
                 p.terminate()
         print("👋 掰掰！")

if __name__ == "__main__":
    main()

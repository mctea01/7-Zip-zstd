# 使用 YubiKey 簽署 Windows Release

## 準備 Windows 電腦

- 安裝 PowerShell 7.3 以上、Git、GitHub CLI、7-Zip 和 Windows SDK 的 SignTool。建議在 Visual Studio Developer PowerShell 中執行 `pwsh`，讓子程序沿用 SDK 工具路徑，也可用 `-SignTool` 指定 `signtool.exe` 的完整路徑。7-Zip 安裝在其他位置時請用 `-SevenZip` 指定路徑。
- 使用預設簽署方式時，安裝適用的 YubiKey 智慧卡驅動程式並插入 YubiKey。簽章憑證需出現在目前使用者的個人憑證存放區，且私鑰可透過 Windows 存取。簽署時依 Windows 或 YubiKey 的提示輸入 PIN、觸碰金鑰。
- 執行 `gh auth login`。GitHub 帳號需要有觸發 Actions 和上傳 Release 資產的權限。

```powershell
Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert |
    Select-Object Subject, Thumbprint, HasPrivateKey
```

## 建置、簽署與上傳

1. 在包含此流程的提交上建立並推送發行 tag。工作流程須先進入預設分支，GitHub 才能接收手動觸發。
2. 在 Windows 的儲存庫目錄執行以下命令，將範例 tag 改為實際版本。

   ```powershell
   $tag = 'v26.06'
   git fetch --tags origin
   git switch --detach "refs/tags/$tag"
   gh workflow run windows-signing.yml --repo mctea01/7-Zip-zstd --ref $tag
   gh run list --repo mctea01/7-Zip-zstd --workflow windows-signing.yml
   ```

3. 等待該次 run 成功，記下 run ID。未簽署的成品保留 14 天。將以下參數換成該次 run ID 和憑證指紋，執行本機簽署與封裝。

   ```powershell
   .\scripts\Publish-WindowsRelease.ps1 -RunId 123456789 -Tag $tag `
       -Thumbprint '0123456789ABCDEF0123456789ABCDEF01234567' -Upload
   ```

腳本處理 x86、x64、ARM64 各自的深色與非深色版本。所有建置成品中的 `.exe` 和 `.dll` 先完成簽署，再驗證 Authenticode 簽章及時間戳，接著封裝六個安裝程式、六份 Codec 壓縮檔與 `TotalCmd.7z`。每個最終安裝程式會再簽署一次，並用 7-Zip 測試其內嵌封存。預設會把這 13 份檔案保存在 `windows-release-<RunId>`，可用 `-OutputPath` 指定新目錄。預設簽署方式使用 SHA-256。若憑證供應商要求不同的 RFC 3161 時間戳伺服器，請傳入 `-TimestampUrl`。

省略 `-Upload` 可先產生本機成品。開啟上傳時，已有對應 Release 就上傳至該 Release，否則建立草稿。草稿可在 GitHub 核對後發布。同名資產預設會使腳本中止。確認要替換時加上 `-ReplaceAssets`，GitHub CLI 會刪除並重新上傳同名檔案。其他平台的資產保留在該 Release 中。

若封裝完成後上傳失敗，已簽署的檔案會保留在本機。確認 Release 狀態後，可從該目錄只補傳缺少的資產。

## 使用自訂簽章腳本

將 `-Thumbprint` 換成 `-SigningScript`，指定本機的 `.cmd` 或 `.ps1` 腳本。

```powershell
.\scripts\Publish-WindowsRelease.ps1 -RunId 123456789 -Tag $tag `
    -SigningScript 'C:\Signing\Sign-File.cmd' -Upload
```

主腳本會對每個待簽檔案呼叫一次自訂腳本。`.cmd` 會收到完整路徑作為第一個參數，請以 `"%~1"` 引用；`.ps1` 則透過 `-Path` 取得完整路徑。自訂腳本應直接修改該檔案，寫入有時間戳的 Authenticode 簽章。簽署失敗時請傳回非零結束碼，或在 PowerShell 中使用 `throw`；若呼叫外部工具，請檢查其結束碼。主腳本仍會用 SignTool 驗證每個檔案的簽章和時間戳，任一步失敗就會中止封裝或上傳。自訂模式由你的腳本選擇憑證、簽章工具和時間戳伺服器，因此請將工具所需的設定放在自訂腳本中。

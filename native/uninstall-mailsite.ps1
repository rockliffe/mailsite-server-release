# Downloads the MailSite 11.2.120 installer, checks it and starts it with this
# command's options: the version to install, or for example --package-path C:\MailSite.zip.
# Everything else, from the questions to the uninstallation, is mailsite-installer.exe's.
& {
    $ErrorActionPreference = 'Stop'
    $version = '11.2.120'
    $expected = 'BE159EB241FC837619CFC9129CEA9FC26B1D030D471A3CB541A78FAC09ED1C3D'
    $address = "https://github.com/rockliffe/mailsite-server-release/releases/download/v$version/mailsite-installer.exe"

    # -PackagePath and the script installer's other options are spelled --package-path here.
    # -InstallTarget has no such name: the version stands alone. Windows PowerShell would
    # run 'D:\Mail Site\' into the option after it, so the closing backslash goes.
    $options = @(foreach ($option in $args) {
        if ("$option" -match '^-InstallTarget:?$') { continue }
        if ("$option" -cmatch '^-[A-Z][A-Za-z]+:?$') { ("$option".TrimEnd(':') -creplace '([A-Z])', '-$1').ToLowerInvariant() }
        elseif ("$option" -match '\s') { "$option".TrimEnd('\') }
        else { "$option" }
    })
    if ($options -notcontains '--gui' -and $options -notcontains '--preview') { $options = @('--console') + $options }

    # Windows PowerShell 5.1 may offer only TLS 1.0, which GitHub refuses.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $name = "MailSiteSetup-" + [Guid]::NewGuid().ToString("N")
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        # Nothing without administrator rights may swap the program between the check and its
        # start: only administrators and Windows may open the folder, from the moment it exists,
        # and it is not in the user's own temporary folder, where the user could rename it.
        $folder = Join-Path ([Environment]::GetFolderPath('Windows')) "Temp\$name"
        $access = New-Object Security.AccessControl.DirectorySecurity
        $access.SetSecurityDescriptorSddlForm('O:BAG:BAD:P(A;OICI;FA;;;BA)(A;OICI;FA;;;SY)')
        if ($PSVersionTable.PSVersion.Major -ge 6) {
            [IO.FileSystemAclExtensions]::Create((New-Object IO.DirectoryInfo $folder), $access)
        } else {
            [void][IO.Directory]::CreateDirectory($folder, $access)
        }
    } else {
        $folder = Join-Path ([IO.Path]::GetTempPath()) $name
        [void](New-Item -ItemType Directory -Path $folder)
    }
    try {
        $installer = Join-Path $folder 'mailsite-installer.exe'
        Write-Host "Downloading the MailSite $version installer..."
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $address -OutFile $installer
        $actual = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
        if ($actual -ne $expected) {
            throw "The downloaded installer is not the one MailSite $version was released with, so it was not started. Expected SHA-256 $expected, got $actual."
        }
        # Who made it, as Windows sees it. The certificate changes every few days, its name does not.
        $signature = Get-AuthenticodeSignature -LiteralPath $installer
        $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { 'nobody' }
        $ours = $signer -like 'CN=Rockliffe Systems, O=Rockliffe Systems, *'
        if ($signature.Status -ne 'Valid' -or -not $ours) {
            $hint = if ($ours) { ' If this server gets no updates from Microsoft, it may lack the certificate Windows checks this with.' } else { '' }
            throw "Windows does not confirm that Rockliffe Systems signed the downloaded installer, so it was not started. Signed by: $signer. Signature: $($signature.Status). $($signature.StatusMessage)$hint"
        }
        & $installer uninstall @options
    } finally {
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    }
} @args

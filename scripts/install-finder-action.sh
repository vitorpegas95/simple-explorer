#!/bin/bash
# Acrescenta "Open with VS Code" ao menu de contexto do Finder (Ações rápidas).
# Para remover: apagar ~/Library/Services/Open with VS Code.workflow
set -euo pipefail
C="$HOME/Library/Services/Open with VS Code.workflow/Contents"
mkdir -p "$C"
cat > "$C/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>NSServices</key><array><dict>
		<key>NSMenuItem</key><dict><key>default</key><string>Open with VS Code</string></dict>
		<key>NSMessage</key><string>runWorkflowAsService</string>
		<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
		<key>NSSendFileTypes</key><array><string>public.item</string></array>
	</dict></array>
</dict></plist>
P
cat > "$C/document.wflow" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>AMApplicationBuild</key><string>523</string>
	<key>AMApplicationVersion</key><string>2.10</string>
	<key>AMDocumentVersion</key><string>2</string>
	<key>actions</key><array><dict>
		<key>action</key><dict>
			<key>AMAccepts</key><dict><key>Container</key><string>List</string><key>Optional</key><true/><key>Types</key><array><string>com.apple.cocoa.string</string></array></dict>
			<key>AMActionVersion</key><string>2.0.3</string>
			<key>AMApplication</key><array><string>Automator</string></array>
			<key>AMParameterProperties</key><dict><key>COMMAND_STRING</key><dict/><key>CheckedForUserDefaultShell</key><dict/><key>inputMethod</key><dict/><key>shell</key><dict/><key>source</key><dict/></dict>
			<key>AMProvides</key><dict><key>Container</key><string>List</string><key>Types</key><array><string>com.apple.cocoa.string</string></array></dict>
			<key>ActionBundlePath</key><string>/System/Library/Automator/Run Shell Script.action</string>
			<key>ActionName</key><string>Run Shell Script</string>
			<key>ActionParameters</key><dict>
				<key>COMMAND_STRING</key><string>/usr/bin/open -b com.microsoft.VSCode "$@"</string>
				<key>CheckedForUserDefaultShell</key><true/>
				<key>inputMethod</key><integer>1</integer>
				<key>shell</key><string>/bin/bash</string>
				<key>source</key><string></string>
			</dict>
			<key>BundleIdentifier</key><string>com.apple.RunShellScript</string>
			<key>CFBundleVersion</key><string>2.0.3</string>
			<key>CanShowSelectedItemsWhenRun</key><false/>
			<key>CanShowWhenRun</key><true/>
			<key>Category</key><array><string>AMCategoryUtilities</string></array>
			<key>Class Name</key><string>RunShellScriptAction</string>
			<key>InputUUID</key><string>6B1F2C0A-3C5B-4C39-9E0F-0C1D5D0F1A01</string>
			<key>OutputUUID</key><string>6B1F2C0A-3C5B-4C39-9E0F-0C1D5D0F1A02</string>
			<key>UUID</key><string>6B1F2C0A-3C5B-4C39-9E0F-0C1D5D0F1A03</string>
			<key>isViewVisible</key><integer>1</integer>
		</dict>
		<key>isViewVisible</key><integer>1</integer>
	</dict></array>
	<key>connectors</key><dict/>
	<key>workflowMetaData</key><dict>
		<key>serviceApplicationBundleID</key><string>com.apple.finder</string>
		<key>serviceApplicationPath</key><string>/System/Library/CoreServices/Finder.app</string>
		<key>serviceInputTypeIdentifier</key><string>com.apple.Automator.fileSystemObject</string>
		<key>serviceOutputTypeIdentifier</key><string>com.apple.Automator.nothing</string>
		<key>serviceProcessesInput</key><integer>0</integer>
		<key>workflowTypeIdentifier</key><string>com.apple.Automator.servicesMenu</string>
	</dict>
</dict></plist>
P
plutil -lint "$C/Info.plist" "$C/document.wflow"
/System/Library/CoreServices/pbs -update
echo "Installed. If it does not show up, restart Finder: killall Finder"

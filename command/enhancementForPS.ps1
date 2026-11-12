# Enhancement for PowerShell

function Enable-AutoCd { #x Enter on a directory path cds into it
	Set-PSReadLineKeyHandler -Key Enter -ScriptBlock {
		param($key, $arg)

		$line = $null
		$cursor = $null
		[Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)

		# A path with spaces arrives quoted: tab completion inserts & 'C:\a b',
		# drag-and-drop / "Copy as path" inserts "C:\a b". Strip the call
		# operator and surrounding quotes so Test-Path sees the raw path.
		$path = $line.Trim() -replace '^&\s*', ''
		if ($path.Length -ge 2) {
			if ($path.StartsWith("'") -and $path.EndsWith("'")) {
				$path = $path.Substring(1, $path.Length - 2).Replace("''", "'")
			}
			elseif ($path.StartsWith('"') -and $path.EndsWith('"')) {
				$path = $path.Substring(1, $path.Length - 2)
			}
		}

		if ($path -and (Test-Path -LiteralPath $path -PathType Container)) {
			$escaped = $path.Replace("'", "''")

			[Microsoft.PowerShell.PSConsoleReadLine]::Replace(
				0,
				$line.Length,
				"Set-Location -LiteralPath '$escaped'"
			)
		}

		[Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
	}
}

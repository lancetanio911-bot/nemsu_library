param(
  [Parameter(Mandatory=$true)][string]$SupabaseUrl,
  [Parameter(Mandatory=$true)][string]$SupabaseAnonKey
)
Set-Location -LiteralPath $PSScriptRoot
flutter run -d chrome --dart-define=SUPABASE_URL=$SupabaseUrl --dart-define=SUPABASE_PUBLISHABLE_KEY=$SupabaseAnonKey

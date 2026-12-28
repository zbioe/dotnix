# proton-pass is an input locked to one version's URL: moved in the given
# flake.nix to the newest stable one, so `nix flake update` locks it
proton_pass_url='https://proton\.me/download/pass/linux/proton-pass_[0-9.]+_amd64\.deb'
newest_proton_pass() {
  local url
  url=$(curl -sf https://proton.me/download/PassDesktop/linux/x64/version.json |
    jq -r '[.Releases[] | select(.CategoryName == "Stable")][0].File[].Url | select(endswith("_amd64.deb"))') || return 0
  [[ $url =~ ^$proton_pass_url$ ]] || return 0
  sed -i -E "s|$proton_pass_url|$url|" "$1"
}

#!/bin/bash
# GitHub. En todas las máquinas, gh con sesión. Las de Claude, que no tienen
# la app de 1Password, reciben además su propia llave SSH: entra a GitHub,
# firma commits a mi nombre y entra a los droplets. Cada llave se puede
# revocar sin tocar las otras máquinas.

if ! command -v gh &>/dev/null; then
	quietly brew install gh
fi

if ! gh auth status &>/dev/null; then
	# Las de Claude registran su llave, y para eso gh pide más permisos
	gh_scopes=""
	if [[ "$PROFILE" == claude ]]; then gh_scopes="--scopes admin:public_key,admin:ssh_signing_key"; fi
	bold "Logging in to GitHub"
	gh auth login --hostname github.com --git-protocol ssh --skip-ssh-key --web $gh_scopes
else
	ok "gh is already logged in to GitHub"
fi

# ssh/config solo acepta la llave de host RSA de GitHub, y git no la guarda si
# ya tiene la Ed25519: ssh diría que la llave cambió, y ni update-dotfiles
# podría bajar el arreglo. Es la de https://api.github.com/meta
GITHUB_HOST_KEY="ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk="
if ssh-keygen -F github.com 2>/dev/null | grep -qF "$GITHUB_HOST_KEY"; then
	ok "GitHub's RSA host key is already saved"
else
	mkdir -p "$HOME/.ssh"
	echo "github.com $GITHUB_HOST_KEY" >> "$HOME/.ssh/known_hosts"
	bold "Saved GitHub's RSA host key"
fi

# download clona por HTTPS porque la Mac nueva aún no tiene llave. Para hacer push, SSH.
# Y el repo se llamaba .dotfiles: las compus de entonces todavía apuntan ahí.
case "$(git -C "$DOTFILES" remote get-url origin)" in
	https://github.com/* | git@github.com:jaimerodas/.dotfiles*)
		git -C "$DOTFILES" remote set-url origin git@github.com:jaimerodas/dotfiles.git
		bold "The dotfiles repo now uses git@github.com:jaimerodas/dotfiles.git"
		;;
esac

if [[ "$PROFILE" != claude ]]; then return 0; fi

# P-384 y no Ed25519, que NIST ya retira. GitHub y Ubuntu aún no aceptan las
# post-cuánticas. bin/rotate-ssh-key quita la llave anterior.
KEY="$HOME/.ssh/id_ecdsa"
# La de un cliente ya no tiene permiso de registrar otra: sigue con la suya
if $CLIENT && [[ -f "$HOME/.ssh/id_ed25519" ]]; then KEY="$HOME/.ssh/id_ed25519"; fi
KEY_TITLE="claude@$(scutil --get LocalHostName)"

if [[ ! -f "$KEY" ]]; then
	bold "Creating this machine's SSH key..."
	mkdir -p "$HOME/.ssh"
	ssh-keygen -q -t ecdsa -b 384 -N "" -C "$KEY_TITLE" -f "$KEY"
fi

# La misma llave entra y firma
if [[ "$(git config --global user.signingkey)" == "$KEY.pub" ]]; then
	ok "GitHub already knows this machine's key"
elif quietly gh ssh-key add "$KEY.pub" --title "$KEY_TITLE" --type authentication \
	&& quietly gh ssh-key add "$KEY.pub" --title "$KEY_TITLE" --type signing; then
	git config --file "$HOME/.gitconfig" user.signingkey "$KEY.pub"
	git config --file "$HOME/.gitconfig" gpg.format ssh
	git config --file "$HOME/.gitconfig" commit.gpgsign true
	bold "GitHub now knows this machine's key, for access and for signing commits"
	note "To let it into a droplet, run this from the daily machine:"
	# Sin <<<: la compu de diario corre fish
	note "echo '$(cat "$KEY.pub")' | ssh HOST 'cat >> ~/.ssh/authorized_keys'"
else
	warn "I could not register the key on GitHub. Run this, then setup again:"
	warn "  gh auth refresh -s admin:public_key,admin:ssh_signing_key"
fi

# Capot ☕︎

**Garde ton Mac éveillé capot fermé**, sans écran externe : une petite app dans la barre des menus, pour macOS 13 Ventura et plus récent (Intel et Apple Silicon).

Pratique quand une app équivalente n'est pas disponible pour ta version de macOS, ou si tu veux un outil minimal dont tu peux lire tout le code (un seul fichier Swift, ~250 lignes).

*English version below.*

## Fonctionnalités

- Activer sans limite, ou pour 30 min / 1 h / 2 h / 4 h / 8 h : la veille normale revient à la fin.
- Coupure automatique sur batterie sous un seuil (15 % par défaut, réglable), avec notification.
- Option « Ouvrir au démarrage de session ».
- Quitter l'app rétablit toujours la veille normale.
- Icône : 🌙 inactif, ☕︎ actif.

## Installation

### Option 1 : télécharger l'app

1. Télécharge `Capot.zip` depuis la page [Releases](../../releases/latest) et décompresse-le.
2. Glisse `Capot.app` dans ton dossier **Applications**.
3. L'app n'est pas signée par un développeur Apple : au premier lancement, fais **clic droit → Ouvrir**, puis **Ouvrir**.
   Si macOS refuse quand même : `xattr -dr com.apple.quarantine /Applications/Capot.app`

### Option 2 : compiler toi-même

Il faut seulement les outils en ligne de commande Xcode (`xcode-select --install`).

```bash
git clone https://github.com/victorg44/capot.git
cd capot
./build.sh        # compile et installe dans ~/Applications/Capot.app
open ~/Applications/Capot.app
```

## Utilisation

1. Clique sur la lune dans la barre des menus → **Activer pour 30 min** (par exemple).
2. **La première fois**, macOS demande ton mot de passe administrateur (voir ci-dessous pourquoi). Ensuite plus jamais.
3. L'icône devient une tasse : tu peux fermer le capot, le Mac continue de tourner.

Vérifier dans le Terminal : `pmset -g | grep SleepDisabled` → `1` quand c'est actif, `0` sinon.

## Comment ça marche

macOS met le Mac en veille à la fermeture du capot quoi qu'il arrive (`caffeinate` ne suffit pas). La seule façon fiable sans écran externe est le réglage système :

```bash
sudo pmset -a disablesleep 1   # activer
sudo pmset -a disablesleep 0   # rétablir
```

Capot bascule ce réglage pour toi. Pour ne pas demander le mot de passe à chaque fois, la première activation installe (après confirmation) une règle sudoers **limitée à ces deux commandes exactes** dans `/etc/sudoers.d/capot`, vérifiée par `visudo` avant installation. Capot ajoute aussi une assertion IOKit pour empêcher la veille d'inactivité.

## ⚠️ Précautions

- Un Mac éveillé **dans un sac fermé peut chauffer fortement**. Garde la coupure batterie activée et préfère les durées limitées.
- Si l'app plante pendant qu'elle est active, la veille reste désactivée : relance Capot (elle détecte l'état) et clique sur **Désactiver**, ou tape `sudo pmset -a disablesleep 0`.

## Désinstallation

```bash
sudo pmset -a disablesleep 0
rm -rf ~/Applications/Capot.app /Applications/Capot.app
rm -f ~/Library/LaunchAgents/local.capot.plist
sudo rm -f /etc/sudoers.d/capot
```

---

## English

**Capot** (French for "lid") is a tiny menu bar app that keeps your Mac awake with the lid closed, no external display needed. macOS 13 Ventura or later, Intel and Apple Silicon.

- **Install:** download `Capot.zip` from [Releases](../../releases/latest), move `Capot.app` to Applications, then right-click → Open the first time (the app is not notarized). Or build it yourself with `./build.sh` (requires Xcode command line tools).
- **Use:** click the moon icon → *Activer* (enable) for a set duration or indefinitely. The first time, macOS asks for your admin password once.
- **How it works:** it toggles `pmset -a disablesleep 1/0`. To avoid password prompts, it installs a sudoers rule in `/etc/sudoers.d/capot` restricted to exactly those two commands.
- **Safety:** auto-disables on battery below a threshold (15 % by default). Beware of heat if the Mac is in a closed bag.
- **Uninstall:** see the commands above.

## Licence

MIT

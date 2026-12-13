# System Widget

Une petite jauge toujours visible, pour Windows, qui affiche d'un coup d'œil la
consommation du GPU, la VRAM, le CPU et la RAM.

*Read this in [English](README.md).*

<img src="docs/screenshot.png" alt="Le widget affichant les jauges GPU, VRAM, CPU et RAM" width="546">

Elle se place au-dessus de la barre des tâches et ne passe jamais derrière,
car l'exécutable est compilé avec le privilège `uiAccess` — le même que la
Loupe ou le clavier visuel. Elle ne se replace au-dessus que si la barre des
tâches l'a réellement recouverte, au lieu de deux fois par seconde — fini le
clignotement.

**Températures** : le thermomètre GPU affiche la température du cœur NVIDIA
(via `nvidia-smi`, sans aucun pilote). Le thermomètre CPU lit le capteur du
processeur lui-même (« CPU Package », ou Tctl/Tdie sur AMD) grâce à la
bibliothèque [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor)
0.9.6 embarquée (MIT) — le moteur de la plupart des outils de capteurs. Lire
ce capteur revient à interroger le processeur directement, ce qu'aucun
programme ordinaire n'a le droit de faire : un pilote noyau est donc
nécessaire, voir [Le pilote du capteur CPU](#le-pilote-du-capteur-cpu). La
lecture exige aussi les droits administrateur : l'installateur lance le widget
élevé, et l'option *Lancer au démarrage de Windows* crée une tâche planifiée
avec privilèges maximaux — aucune fenêtre UAC à l'ouverture de session. Sans
le pilote ou sans ces droits, le thermomètre reste vide plutôt que d'inventer
un chiffre. Les binaires livrés sont dans `lib/` (LibreHardwareMonitor et ses
dépendances d'exécution, MIT) — tout le reste se compile depuis les sources.

## Installation

1. [**Téléchargez le dépôt en ZIP**](https://github.com/Defacedz/system-usage-widget/archive/refs/heads/main.zip)
   (ou *Code → Download ZIP* en haut de cette page)
2. Décompressez-le où vous voulez
3. Double-cliquez sur **`Installer.bat`** et acceptez la demande d'élévation

Trois clics, rien à taper, et vous pouvez lire chaque ligne avant de l'exécuter —
le bon réflexe pour un programme qui installe un pilote.

Widget fermé à la main ? Double-cliquez sur **`Launch.bat`** pour le relancer —
sans réinstaller. S'il n'est pas encore installé, il propose de lancer
l'installateur.

Les mises à jour suivantes tiennent en un clic : le widget surveille ce dépôt,
son contour passe à l'orange quand une version plus récente existe, et
*Mise à jour disponible* dans le menu clic droit la télécharge et l'installe.

<details>
<summary>Installation en une ligne (généralement bloquée par Defender)</summary>

```powershell
irm https://raw.githubusercontent.com/Defacedz/system-usage-widget/main/web-install.ps1 | iex
```

Les versions récentes de Microsoft Defender refusent de l'exécuter : télécharger
et exécuter en une seule ligne est la forme exacte d'un « dropper » de logiciel
malveillant, la commande est donc tuée avant de démarrer
(`Trojan:Win32/Commando.A!ml` ; PowerShell répond simplement *Accès refusé*).
Cette détection porte sur la forme de la commande, pas sur ce qu'elle
télécharge — votre machine n'a rien d'anormal. Prenez le ZIP ci-dessus.

</details>

### Ce que fait l'installateur

- Compile `SystemWidget.cs` **sur votre machine**, avec le compilateur C# déjà
  inclus dans Windows. Rien n'est téléchargé en dehors des sources de ce dépôt,
  aucune chaîne de compilation à installer.
- Crée un certificat auto-signé `CN=SystemWidget Local` et l'ajoute au magasin
  racine de confiance de la machine. Windows n'accorde `uiAccess` qu'à un
  exécutable signé et installé sous `Program Files` : les deux étapes sont donc
  indispensables pour que le widget reste au-dessus de la barre des tâches.
  **Ajouter un certificat racine n'est pas un geste anodin** — voir
  [Désinstallation](#désinstallation) pour le retirer.
- Copie le binaire signé dans `C:\Program Files\SystemWidget\` et le lance.

## Fonctions

- **GPU W** — consommation électrique, en pourcentage de la limite de la carte
- **VRAM** — mémoire vidéo utilisée
- **CPU** — utilisation totale du processeur
- **RAM** — mémoire physique utilisée
- Dégradé de couleur continu : vert au repos, orange, puis rouge près de la limite
- **Ne gêne pas les jeux** : la jauge se masque dès qu'une application plein
  écran est au premier plan, y compris en plein écran sans bordure, et cesse
  de se remettre au premier plan — elle ne peut donc plus faire sortir un jeu
  de son mode d'affichage
- Survol d'une jauge pour les chiffres exacts (watts, Go, charge du moteur)
- Glisser pour déplacer, position mémorisée ; opacité réglable ; lancement au
  démarrage de Windows en option
- **English, Français, Español, Deutsch** — clic droit → Langue
- **Deux thèmes** — clic droit → Thème : le *Sombre* d'origine, ou *Ivoire*,
  bâti sur la palette d'Anthropic, pour que le panneau se pose sur une barre
  des tâches claire au lieu d'y faire un trou noir
- **Mises à jour intégrées** — le widget compare sa version à ce dépôt toutes
  les 6 heures, et à chaque clic sur *Actualiser* ; quand une nouvelle version
  est publiée, le contour passe à l'orange Claude et une entrée *Mise à jour
  disponible* apparaît en tête du clic droit

## Prérequis

- Windows 10 ou 11
- .NET Framework 4.x (présent sur tout Windows encore supporté — rien à installer)
- **Carte NVIDIA** pour les jauges GPU et VRAM : elles lisent `nvidia-smi`,
  fourni avec le pilote NVIDIA. Sur une autre carte, ces deux jauges affichent
  `--` ; le CPU et la RAM continuent de fonctionner.

## D'où viennent les mesures

| Jauge | Source |
|---|---|
| CPU | `GetSystemTimes`, échantillonné une fois par seconde |
| RAM | `GlobalMemoryStatusEx` |
| GPU W, VRAM | `nvidia-smi --query-gpu=...`, un appel masqué par seconde |

Ces quatre mesures n'utilisent que des fonctions documentées de Windows et
`nvidia-smi`. La **température du processeur** fait exception : elle réclame un
pilote noyau.

## Le pilote du capteur CPU

La température du processeur se trouve dans un registre que seul le noyau peut
lire. LibreHardwareMonitor 0.9.6 y accède via [PawnIO](https://pawnio.eu), un
pilote signé qui n'exécute que de petits modules vérifiés, au lieu d'ouvrir le
noyau à qui le demande. **L'installateur le télécharge et l'installe pour
vous**, depuis sa publication officielle, après avoir vérifié l'empreinte
SHA-256 exacte du fichier et sa signature Authenticode. En cas d'échec,
l'installation continue et le thermomètre CPU reste simplement vide.

PawnIO est un programme distinct : retirez-le depuis *Paramètres → Applications*
comme n'importe quel autre. Le widget continue de fonctionner sans lui.

**Si vous avez installé une version antérieure à septembre 2026**, elle
embarquait LibreHardwareMonitor 0.9.3, qui utilise **WinRing0** — un pilote
inscrit sur la liste noire de Microsoft ([CVE-2020-14979](https://nvd.nist.gov/vuln/detail/CVE-2020-14979) :
n'importe quel programme local peut atteindre le noyau à travers lui), que les
versions récentes de Defender signalent sous le nom
`VulnerableDriver:WinNT/Winring0`. La mise à jour le supprime : l'installateur
arrête et efface le service `R0SystemWidget` ainsi que son fichier
`SystemWidget.sys`. C'est la raison d'être de ce changement.

En dehors de ce pilote, le widget tourne sous votre propre compte, ne lit rien
d'autre, n'accède pas au réseau et n'envoie aucune télémétrie.

## Ajouter une langue

Tout se trouve dans la classe `I18n` de `SystemWidget.cs`. Copiez un des blocs
`English()` / `French()`, traduisez les valeurs, puis ajoutez-le à `Catalog` :

```csharp
public static readonly Strings[] Catalog = { English(), French(), Spanish(), German(), Italian() };
```

Le menu des langues et le fichier de configuration sont tous deux pilotés par
`Catalog` : il n'y a rien d'autre à brancher. Enregistrez le fichier en
**UTF-8 avec BOM**. Les contributions sont bienvenues.

## En cas de problème

**Mise à jour disponible, mais le clic semble ne rien faire (versions
2026.12.13 à 2026.12.15).** Sous Windows 11 avec Windows Terminal comme
terminal par défaut, ces versions lançaient l'installateur dans une console qui
ne s'affichait jamais. Les installateurs récents le détectent et continuent sans
fenêtre : le clic marche donc en général quand même, le widget disparaît
quelques secondes puis revient à jour. Sinon, double-cliquez une fois
`Installer.bat` depuis le ZIP (voir [Installation](#installation)). Depuis
2026.12.16, les mises à jour se font sans aucune fenêtre et repassent d'elles-
mêmes par une fenêtre visible si jamais elles se bloquent.

**GPU et VRAM affichent `--`.** `nvidia-smi` est introuvable ou n'a rien
renvoyé. Le widget le cherche dans `System32` puis dans
`Program Files\NVIDIA Corporation\NVSMI`, avant de se rabattre sur le `PATH`.
Sur une carte non NVIDIA, c'est le comportement attendu. Survolez la jauge
GPU : l'infobulle donne la raison exacte, y compris ce que `nvidia-smi` a
répondu.

**La jauge GPU affiche un pourcentage mais l'infobulle ne donne aucun
wattage.** Cette carte ne rapporte pas `power.draw` — c'est courant sur les
cartes de portable. La jauge se rabat alors sur la charge du moteur
graphique, et l'infobulle le précise. Chaque champ est lu indépendamment :
un champ manquant ne vide plus les autres.

**Le widget a disparu.** Une application plein écran est au premier plan ; il
revient tout seul. Décochez *Masquer en plein écran* pour le garder visible
par-dessus une vidéo en plein écran — au prix de son retour par-dessus les jeux.

## Désinstallation

1. Clic droit sur le widget → *Quitter*
2. Supprimez `C:\Program Files\SystemWidget`
3. Supprimez `%APPDATA%\SystemWidget`
4. Retirez le certificat : `certlm.msc` → *Autorités de certification racines
   de confiance* → *Certificats* → supprimez **SystemWidget Local**, puis
   faites de même dans *Éditeurs approuvés* et *Personnel*

## Licence

MIT — voir [LICENSE](LICENSE).

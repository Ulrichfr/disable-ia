# disable-ia

RAIW traite les photos que vous avez générées vous-même, sur votre ordinateur. Vous déposez des copies. Les photos d'origine ne sont pas modifiées.

Sur ce Mac, ou sur un Windows sans carte NVIDIA, le programme enlève un logo ou un texte qu'il reconnaît, puis les informations cachées du fichier. Il ne refait pas la photo. Une marque invisible dans l'image peut donc rester.

Pour viser cette marque, la photo est refaite sur un ordinateur qui a une carte NVIDIA, en particulier un RTX Spark. Depuis le Mac, le choix **L'autre ordinateur** envoie des copies seulement vers l'adresse affichée par le Spark, sur votre réseau. Elles ne vont pas sur un site. Le résultat revient dans le dossier de sortie.

Le programme dit ce qu'il a pu faire. Il ne peut pas prouver que la marque invisible a disparu. Il ne vise pas les logos des agences photo, ni les images qui ne vous appartiennent pas.

Le traitement vient de [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks) (Apache-2.0, Victor Kuznetsov). Ce dépôt est l'interface : application Mac, page web, Windows, et Windows pour les cartes RTX.

**[Télécharger la 1.1.0](https://github.com/Ulrichfr/disable-ia/releases/latest)** · **[Tutoriel détaillé](docs/tuto-web.md)**

## Ce que vous pouvez choisir

| Choix | Ce qu'il fait |
| --- | --- |
| **Logo et infos** | Enlève un logo ou un texte reconnu, puis les informations cachées du fichier. La photo n'est pas refaite. C'est le choix de départ. |
| **Seulement le logo** | Enlève un logo ou un texte reconnu. La zone est reconstruite. |
| **Seulement les infos** | Enlève les informations cachées du fichier. Les pixels ne changent pas. |
| **Seulement regarder** | Dit ce que le fichier laisse lire. N'écrit aucune photo. |
| **Refaire la photo** | Visible seulement si cet ordinateur a une carte NVIDIA. L'image est refaite, puis les informations du fichier partent. |
| **L'autre ordinateur** | Dans l'application Mac. Envoie des copies au RTX Spark et ramène le résultat ici. |

Un zip de photos est accepté partout. La page renvoie un zip de résultats. Sur Mac, **Zip des résultats** écrit l'archive dans le dossier de sortie.

Un logo que le programme ne connaît pas reste en place. Un résultat **Fait** veut dire que le fichier a été écrit et que le programme ne lit plus ce qu'il sait lire. Cela ne veut pas dire que la photo a l'air naturelle.

## Choisir une archive

| Archive | Machine | Rôle |
| --- | --- | --- |
| `RAIW-mac.dmg` | Mac, macOS 14 ou plus récent | Glisser RAIW vers Applications. Le premier lancement installe le traitement. |
| `RAIW-mac.zip` | Mac | La même application, sans image disque. |
| `RAIW-web.zip` | Mac | La page seule. Double-clic sur `install.command`. |
| `RAIW-windows.zip` | Windows | La page. Elle enlève le logo et les infos. Elle ne refait pas la photo. |
| `RAIW-windows-nvidia.zip` | Windows, carte RTX | La même page, plus Refaire la photo. PC classique : CUDA 12.8. RTX Spark : CUDA 13.4. |

L'application Swift ne se compile pas pour Windows. Sur Windows, RAIW est la page web lancée sur le PC. L'installeur Windows n'a pas été exécuté depuis le Mac qui a préparé ces archives : la vérification CUDA se fait à la fin de `installer.bat`, sur la machine qui a la carte.

## Trois démarrages

**Mac.** Ouvrez `RAIW-mac.dmg`, glissez RAIW vers Applications. Au premier lancement, clic droit sur l'application, puis **Ouvrir**. Cliquez sur **Installer le traitement**, déposez vos photos, laissez **Logo et infos**, lancez. Les résultats vont dans `~/Pictures/RAIW`. Pour refaire la photo, choisissez **L'autre ordinateur** et collez l'adresse affichée par le RTX Spark.

**Windows, sans carte NVIDIA.** Décompressez `RAIW-windows.zip`. Installez [Git pour Windows](https://git-scm.com/download/win) si `git` est inconnu. Double-cliquez sur `installer.bat`, attendez la fin, puis sur `RAIW.bat`.

**RTX, y compris le RTX Spark.** Décompressez `RAIW-windows-nvidia.zip`, pas l'archive web du Mac. Double-cliquez sur `installer.bat`. Quand la fenêtre affiche le nom de la carte, lancez `RAIW.bat`. Le choix **Refaire la photo** apparaît en haut de la page. Laissez cette fenêtre ouverte si le Mac doit lui envoyer des photos. Le pas à pas, le pilote et la différence entre un PC x64 et le Spark sont dans le [tutoriel](docs/tuto-web.md).

## Mettre à jour

Le bouton **Mettre à jour le traitement** met à jour [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks). Il ne met pas à jour cette interface. Pour une nouvelle version de RAIW, reprenez l'archive sur la page [Releases](https://github.com/Ulrichfr/disable-ia/releases).

Sur un RTX Spark, ce bouton réinstalle le wheel ARM `torch 2.14.0+cu134`. Il ne le remplace pas par le wheel x64.

## Compiler sur Mac

Xcode et Swift 6 suffisent. [uv](https://docs.astral.sh/uv/) installe Python 3.12 au premier lancement.

```bash
git clone https://github.com/Ulrichfr/disable-ia.git
cd disable-ia
make test
make app
```

`make app` signe l'application localement et la copie dans `~/Applications`. `make package` reconstruit les cinq archives dans `dist/`. `make verify` contrôle le retrait de métadonnées plantées pour l'essai. Sur un Mac sans NVIDIA, la partie SynthID de cet essai s'arrête avant de modifier l'image : c'est le comportement prévu.

Le tutoriel complet, avec chaque écran, les archives zip, le réseau local et le dépannage, est dans [docs/tuto-web.md](docs/tuto-web.md). Chaque archive le recopie sous le nom `TUTO.md`.

## Licence

L'interface de ce dépôt accompagne un usage personnel sur vos propres images. Le moteur téléchargé par l'installeur reste celui de Victor Kuznetsov, sous [Apache-2.0](https://github.com/wiltodelta/remove-ai-watermarks/blob/main/LICENSE). Il n'est pas recopié dans ce dépôt : l'installation en fait une copie partielle sur la machine.

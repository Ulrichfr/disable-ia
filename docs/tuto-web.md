# Tutoriel RAIW

RAIW traite des photos sur votre ordinateur. La page du navigateur et l'application Mac font la même chose. Rien n'est envoyé sur Internet pendant le traitement sur cette machine : la page écoute http://127.0.0.1:8765/.

Le programme sert pour les photos que vous avez générées. Il ne vise pas les logos des agences photo, ni les images qui ne vous appartiennent pas.

Le traitement vient du projet [remove-ai-watermarks](https://github.com/wiltodelta/remove-ai-watermarks). RAIW est l'interface. Le bouton **Mettre à jour le traitement** met à jour ce traitement. Pour une nouvelle interface, reprenez l'archive sur https://github.com/Ulrichfr/disable-ia/releases.

## 1. Choisir le bon paquet

| Vous êtes sur | Archive | Ce que vous obtenez |
| --- | --- | --- |
| Mac, et vous voulez l'application | `RAIW-mac.dmg` | RAIW dans le dossier Applications. |
| Mac, et vous voulez seulement la page | `RAIW-web.zip` | Un double-clic sur `install.command`. |
| Windows, sans carte NVIDIA | `RAIW-windows.zip` | La page. Logo et infos. Elle ne refait pas la photo. |
| Windows avec une RTX 20, 30, 40 ou 50 | `RAIW-windows-nvidia.zip` | La même page, plus Refaire la photo. CUDA 12.8. |
| RTX Spark (Windows 11 sur ARM) | `RAIW-windows-nvidia.zip` | La même page. L'installeur reconnaît ARM et pose CUDA 13.4. |

`RAIW-web.zip` est le paquet Mac. Il ne s'installe pas sur le Spark. Le DGX Spark, sous Linux, n'est pas ce paquet non plus : le RTX Spark visé ici est le PC Windows sur ARM.

## 2. Installer sur Mac

### L'application

1. Ouvrez `RAIW-mac.dmg`.
2. Glissez **RAIW** vers le dossier **Applications**.
3. Au premier lancement, macOS peut bloquer une application signée localement. Clic droit sur RAIW, puis **Ouvrir**, puis confirmez.
4. Cliquez sur **Installer le traitement**. Il faut une connexion. Le script installe ce qu'il faut dans `~/Library/Application Support/RAIW`.
5. Déposez des images, un dossier ou un zip. Le dossier de sortie proposé est `~/Pictures/RAIW`.
6. Laissez **Logo et infos**, puis lancez.

Les originaux ne sont pas écrasés. Si un résultat porterait le même nom qu'un fichier déjà présent, RAIW ajoute un suffixe.

**Zip des résultats** écrit une archive `RAIW-` suivie de la date, dans le dossier de sortie. **Page sur ce Mac** ouvre cette page dans le navigateur. Elle écoute seulement ce Mac. **Mettre à jour** récupère la dernière version du traitement. Vos photos ne partent pas.

### Envoyer les photos au RTX Spark

Ce Mac enlève le logo et les informations du fichier. Il ne refait pas la photo. Pour viser la marque invisible, l'application peut envoyer des copies à l'autre ordinateur.

1. Sur le Spark, installez `RAIW-windows-nvidia.zip`, lancez `RAIW.bat`, et laissez la fenêtre ouverte. Elle affiche une adresse avec un jeton, de la forme `http://192.168.x.x:8765/?token=…`.
2. Sur le Mac, dans RAIW, choisissez **L'autre ordinateur**.
3. Collez cette adresse. Si le jeton est déjà dedans, le second champ peut rester vide.
4. Déposez les photos et cliquez sur **Envoyer à l'autre ordinateur**.
5. Les originaux restent sur le Mac. Les copies traversent votre réseau, pas un site internet. Les résultats reviennent dans le dossier de sortie.

Le premier envoi est long : le Spark télécharge les modèles. Le programme dit ce qu'il a fait. Il ne peut pas prouver que la marque invisible a disparu.

### La page seule

1. Décompressez `RAIW-web.zip`.
2. Double-cliquez sur `install.command`.
3. Si macOS bloque le fichier, clic droit, puis **Ouvrir**.
4. Au premier lancement, le Terminal installe le moteur. Laissez cette fenêtre ouverte : c'est le service.
5. Le navigateur s'ouvre sur http://127.0.0.1:8765/.

Depuis les sources, dans le dossier du dépôt :

```bash
scripts/bootstrap-engine.sh
scripts/serve.sh
```

Puis ouvrez http://127.0.0.1:8765/.

## 3. Installer sur Windows

1. Installez [Git pour Windows](https://git-scm.com/download/win) si la commande `git` est inconnue. Fermez puis rouvrez une fenêtre si l'installeur le demande.
2. Décompressez `RAIW-windows.zip`.
3. Double-cliquez sur `installer.bat`. La fenêtre installe uv, Python 3.12 et le moteur dans `%LOCALAPPDATA%\RAIW`. Attendez le message de fin.
4. Double-cliquez sur `RAIW.bat`. Le navigateur s'ouvre sur http://127.0.0.1:8765/.

Cet installeur ne permet pas de refaire la photo. Ce choix n'y apparaît pas.

Pour arrêter, fermez la fenêtre noire titrée RAIW.

## 4. Installer sur une carte NVIDIA

Prenez `RAIW-windows-nvidia.zip`. Le déroulement est le même : `installer.bat`, puis `RAIW.bat`. L'installeur ajoute PyTorch CUDA et le profil qui régénère les pixels. Comptez plusieurs gigaoctets.

### PC Windows classique

`nvidia-smi` doit annoncer CUDA 12.8 ou plus récent. Un pilote plus ancien se met à jour depuis le site NVIDIA, puis on relance `installer.bat`. Les RTX 20, 30, 40 et 50 sont visées. Le toolkit CUDA séparé n'est pas nécessaire : le pilote de la carte suffit.

L'installeur pose PyTorch depuis l'index CUDA 12.8, puis le profil qwen-zimage. À la fin, une ligne JSON doit contenir `"cuda": true` et le nom de la carte. Si cette ligne dit le contraire, le pilote n'est pas vu : mettez-le à jour et relancez `installer.bat`.

### RTX Spark

Le RTX Spark est un Windows 11 sur ARM, puce GB10. Le même `installer.bat` le reconnaît.

1. Mettez Windows à jour, redémarrez, et installez le pilote NVIDIA prévu pour le RTX Spark. `nvidia-smi` doit annoncer CUDA 13.4 ou plus.
2. Décompressez `RAIW-windows-nvidia.zip`.
3. Double-cliquez sur `installer.bat`.
4. L'installeur pose le PyTorch natif `torch 2.14.0+cu134` et `torchvision 0.29.0+cu134`, depuis l'index NVIDIA `pypi.nvidia.com`. Le wheel CUDA 12.8 est un wheel x64 : il ne convient pas à ce PC, et l'installeur ne l'utilise pas quand il voit Windows ARM.
5. Le Python installé doit être ARM64. Si un `uv` x64 est déjà devant dans le PATH, la fenêtre s'arrête et le dit. Retirez ce `uv` du PATH, fermez la fenêtre, relancez `installer.bat`. L'installeur posera alors le `uv` ARM64.
6. À la fin, la fenêtre doit montrer `"cuda": true` et une version qui contient `2.14.0+cu134`.
7. Double-cliquez sur `RAIW.bat`.

Le haut de la page affiche le nom de la carte. Le choix **Refaire la photo** apparaît seulement dans ce cas. **Mettre à jour le traitement** conserve la version prévue pour le Spark. Il ne la remplace pas par celle d'un PC classique.

Le Spark partage sa mémoire avec le système, jusqu'à 128 Go selon le modèle. Le premier passage **Refaire la photo** télécharge les modèles, plusieurs dizaines de gigaoctets, dans `%LOCALAPPDATA%\RAIW\huggingface`. Prévoyez cette place libre avant de lancer.

## 5. Premier passage, image par image

Faites ce parcours sur une copie, avec une image que vous avez générée.

1. Ouvrez la page, ou l'application.
2. Déposez une seule photo.
3. Choisissez **Seulement regarder** et lancez. Le rapport s'affiche. Aucune photo n'est écrite.
4. Revenez sur **Logo et infos**. Laissez **Reconstruire la zone du logo** sur **Équilibré**.
5. Lancez. Le premier passage télécharge un modèle. La barre peut sembler immobile pendant ce téléchargement.
6. Lisez l'état sous le nom. **Fait** veut dire qu'une photo a été écrite et que le programme ne lit plus ce qu'il sait lire. **Il reste quelque chose** veut dire qu'une photo a été écrite et que le détail nomme encore quelque chose.
7. Téléchargez le résultat, ou, sur Mac, cliquez sur **Zip des résultats**.
8. Passez la photo obtenue dans **Seulement regarder**. Comparez avec le premier rapport.

Ce second rapport dit ce que le programme sait encore lire. Il ne dit pas que la photo a l'air naturelle. Sur ce Mac, la marque invisible dans l'image est encore là : la photo n'a pas été refaite.

Sur une carte NVIDIA, après ce parcours, vous pouvez choisir **Refaire la photo** sur une copie. Le premier fichier télécharge un autre jeu de modèles, beaucoup plus lourd. Le résultat est une image refaite, puis débarrassée des informations du fichier. Le détail le rappelle : le programme ne peut pas vérifier que la marque invisible a disparu.

## 6. Déposer un lot

La zone indique **Déposez vos photos, ou un zip qui les contient**.

- Glissez plusieurs fichiers, ou cliquez pour les choisir.
- Un dossier entier se dépose dans l'application Mac. La page web prend des fichiers et des zip.
- Un fichier `.zip` est ouvert. Les images qu'il contient rejoignent le lot. Les autres fichiers sont ignorés. Les dossiers `__MACOSX` aussi. Une archive protégée par un mot de passe est refusée.
- Formats acceptés : PNG, JPEG, WebP, HEIC, TIFF, AVIF, et les autres images du sélecteur.
- 40 images au maximum par lot, 80 Mo par image.
- **Retirer** enlève un fichier du lot avant le lancement. Le fichier sur le disque n'est pas touché.

La page travaille sur des copies. L'application écrit dans le dossier de sortie et ne modifie pas la source.

## 7. Choisir le traitement

| Traitement | Effet |
| --- | --- |
| **Logo et infos** | Logo ou texte reconnu, puis informations cachées du fichier, puis relecture. Choix coché au départ. La photo n'est pas refaite. |
| **Seulement le logo** | Logo ou texte reconnu. La zone est reconstruite. |
| **Seulement les infos** | Informations cachées du fichier. Les pixels ne changent pas. |
| **Seulement regarder** | Rapport seul. |
| **Refaire la photo** | Visible seulement si cet ordinateur a une carte NVIDIA. L'image est refaite, puis les informations du fichier partent. |

Une phrase sous les choix rappelle l'effet. Le bouton du bas prend le nom de l'action : **Lancer sur cet ordinateur**, **Enlever le logo**, **Enlever les infos**, **Regarder** ou **Refaire la photo**. Sur Mac, les boutons disent **Lancer sur ce Mac** et **Envoyer à l'autre ordinateur**.

### Reconstruire la zone du logo

**Logo et infos** et **Seulement le logo** montrent ce menu. Il reconstruit l'endroit où le logo a été enlevé.

- **Équilibré** est le choix de départ. Le premier usage télécharge un modèle.
- **Plus soigné** demande beaucoup de mémoire, environ 4,7 Go.
- **Simple** ne télécharge rien. Le rendu est plus grossier.
- **Au choix** prend le plus soigné s'il est là, sinon l'équilibré, sinon le simple.

**Seulement le logo** a aussi la case **Enlever aussi les informations cachées du fichier**. Elle est cochée au départ.

**Seulement les infos** a la case **Garder l'auteur et le titre**. Cochée, elle garde ces champs.

**Logo et infos** enlève toujours les informations cachées du fichier.

## 8. Lire le résultat

1. Cliquez sur le bouton d'action.
2. Le lot affiche une progression, `1 / 3` par exemple. Un seul traitement tourne à la fois.
3. Chaque image montre la source et, quand un fichier a été écrit, le résultat.
4. **Télécharger cette photo** enregistre une photo. **Télécharger toutes les photos** enregistre un zip de tous les résultats.

Les états :

- **Fait** : une photo a été écrite, et le programme ne lit plus ce qu'il sait lire.
- **Il reste quelque chose** : une photo a été écrite, et le détail nomme encore quelque chose.
- **Pas de logo trouvé** : **Seulement le logo** n'a rien trouvé. Aucune photo n'est écrite dans ce cas.
- **Regardé** : le rapport s'affiche, sans photo produite.
- **Échec** : le détail sous le nom explique l'erreur.
- **Annulé** : vous avez cliqué sur **Arrêter**.

**Arrêter** interrompt la photo en cours et laisse les suivantes de côté. Les photos déjà terminées restent téléchargeables.

Après **Logo et infos**, le détail dit ce qui a été enlevé. Le programme ne peut pas affirmer que la photo a l'air naturelle.

Après **Refaire la photo**, la phrase rappelle que l'image a été refaite et que le programme ne peut pas vérifier que la marque invisible a disparu. S'il lit encore quelque chose, l'état reste **Il reste quelque chose**.

## 9. La marque invisible, en clair

Certaines photos générées portent une marque dans l'image elle-même. Les fabricants l'appellent parfois SynthID. L'enlever demande de refaire la photo. Cela se fait sur un ordinateur qui a une carte NVIDIA, avec le paquet `RAIW-windows-nvidia.zip`.

Sur un Mac, et avec le paquet Windows sans cette carte, cette étape n'est pas lancée. Un résultat **Fait** de **Logo et infos** ne la remplace pas.

Le programme ne peut pas vous montrer « marque présente », puis « marque absente ». Il peut refaire la photo, puis enlever les informations du fichier. Il ne peut pas vérifier ensuite que la marque a disparu.

Le premier fichier télécharge les modèles dans le dossier `huggingface` cité plus bas. Une carte avec 12 Go de mémoire est le cas confortable pour un PC classique. Une carte plus petite peut échouer faute de mémoire. Sur le Spark, la mémoire est bien plus large. Le temps du premier fichier se compte en téléchargement, puis en calcul.

Réservez **Refaire la photo** aux images que vous avez générées.

## 10. Mettre à jour le traitement

Le haut de la page affiche la version du traitement, par exemple `Traitement version 0.78.0`. **Mettre à jour le traitement** récupère la dernière version, remplace la copie locale, et réinstalle ce qu'il faut. Attendez la fin avant de lancer un lot. Un lot déjà en cours bloque la mise à jour.

Ce bouton ne télécharge pas une nouvelle version de l'application RAIW. Celle-ci se reprend sur la page des releases de disable-ia.

Sur un PC x64 avec le paquet NVIDIA, la mise à jour réinstalle PyTorch CUDA 12.8 après les bibliothèques, pour qu'un wheel CPU ne prenne pas sa place. Sur un RTX Spark, elle réinstalle `torch 2.14.0+cu134` et `torchvision 0.29.0+cu134` avant les bibliothèques, et elle fige ces versions pour que l'installation suivante ne les remplace pas.

## 11. Arrêter la page

- Paquet Mac : fermez la fenêtre du Terminal ouverte par `install.command`.
- Application Mac : la page lancée par **Page sur ce Mac** s'arrête avec l'application. Une fenêtre de Terminal lancée à part se ferme à part.
- Windows : fermez la fenêtre noire titrée RAIW.

La page ne répond plus ensuite. Relancez `install.command`, **Page sur ce Mac** ou `RAIW.bat` pour la rouvrir.

## 12. Ouvrir la page aux autres appareils du réseau

Par défaut, un téléphone ou un autre ordinateur ne peut pas joindre la page.

Sur Mac, depuis le dossier du dépôt :

```bash
scripts/serve.sh --lan
```

La commande affiche une adresse et un jeton, de la forme `http://192.168.x.x:8765/?token=…`. Ouvrez cette adresse exacte sur l'autre appareil, sur le même réseau. Sans le jeton, la page refuse l'accès. Le jeton change à chaque lancement. Les images déposées passent alors sur le Mac qui héberge le service.

## 13. Où vont les fichiers

Les images déposées dans la page sont des copies. Elles restent deux jours, puis elles sont effacées.

- Mac : `~/Library/Application Support/RAIW/web-jobs`
- Windows : `%LOCALAPPDATA%\RAIW\web-jobs`

Les modèles téléchargés pour reconstruire un logo, ou pour refaire la photo, se rangent à côté, dans le dossier `huggingface`.

L'application Mac écrit les résultats dans le dossier choisi, `~/Pictures/RAIW` par défaut. Le moteur et Python restent dans `~/Library/Application Support/RAIW` sur Mac, et dans `%LOCALAPPDATA%\RAIW` sur Windows.

## 14. En cas de blocage

- La page ne s'ouvre pas. Le Terminal, ou la fenêtre RAIW, doit rester ouvert. L'adresse est http://127.0.0.1:8765/. Si une autre fenêtre utilise déjà ce port, fermez l'ancien service avant d'en lancer un nouveau.
- « Le traitement n'est pas installé ». Relancez `install.command` ou `installer.bat`, et attendez la fin. Il faut Git et une connexion pour le premier téléchargement.
- macOS refuse `install.command` ou RAIW.app. Clic droit, **Ouvrir**.
- Le premier **Logo et infos** avec **Équilibré** ou **Plus soigné** télécharge un modèle. La barre avance peu pendant ce téléchargement.
- Un lot de plus de 40 photos, ou un fichier de plus de 80 Mo, est refusé. Découpez le lot.
- **Refaire la photo** n'apparaît pas. Le paquet doit être `RAIW-windows-nvidia.zip`, `installer.bat` doit avoir vu la carte, et la page doit avoir été rouverte avec `RAIW.bat`. Sur un Mac, le choix reste masqué : pour viser la marque, utilisez **L'autre ordinateur**.
- Sur le Spark, l'installeur parle d'un `uv` x64 ou d'un Python qui n'est pas ARM64. Retirez le `uv` x64 du PATH, supprimez le dossier `%LOCALAPPDATA%\RAIW\venv` si le message le demande, puis relancez `installer.bat`.
- Sur le Spark, le pilote annonce une CUDA inférieure à 13.4. Installez le pilote RTX Spark, redémarrez, relancez `installer.bat`.
- La régénération échoue faute de mémoire ou de place disque. Libérez plusieurs dizaines de gigaoctets pour les modèles, puis relancez une seule image.
- **Mettre à jour** semble ne rien faire. Attendez la fin du lot en cours. Le message « Déjà à jour » veut dire que la copie du moteur est déjà sur le dernier commit.

## 15. Recompiler l'application Mac

Depuis le dossier du dépôt, avec Xcode installé :

```bash
make test
make app
```

`make app` signe RAIW localement et le copie dans `~/Applications`. Fermez l'application avant cette copie si elle est ouverte. `make package` reconstruit les cinq archives dans `dist/`.

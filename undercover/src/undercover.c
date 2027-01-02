/* Undercover : confie scripts/ à VISE, et montre la jauge de suspicion du jeu pour les personnes suivies par nos scripts.
 *
 * Dans le jeu (1.0.2.1), la liste des témoins du joueur est mise à jour en 0x1A8010. Pour chaque témoin hors de l'image, elle
 * réserve une des 16 places de l'arc tourné vers lui, y met angle, valeur et couleur, puis la rend. Juste après elle, au même
 * endroit et avec les mêmes fonctions, nous faisons de même pour nos témoins. Le dessin et les conditions d'affichage sont
 * ceux du jeu. Si le code n'est pas exactement celui attendu, on ne se branche pas.
 *
 * Le script écrit par vise.storage : "jauge":"<n>;<poignée, 32 chiffres hexa><valeur, 2 chiffres hexa>...".
 * On lui répond par l'événement VISE « undercover.jauge » : branché ou non, et qui a sa jauge à l'écran.
 *
 * Compiler : cc -shared -fPIC -O2 -Wall -Wextra -fvisibility=hidden undercover.c -o ../libundercover.so
 */
#define _GNU_SOURCE
#include "pengvin_mod.h"
#include <fcntl.h>
#include <stdio.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define LOG(h, niveau, texte) (h)->log((h)->ctx, (niveau), PENGVIN_UTF8_LIT(texte))
#define MAX 8
#define PERIME 3.0 /* s sans nouvelles du script : on rend la main au jeu */
#define VITE 1.6f  /* par seconde : la jauge glisse au lieu de sauter */

#define RVA_APPEL 0x1A7A8Fu
#define RVA_TEMOINS 0x1A8010u /* (liste) : +8 le joueur, +0x20 fiches, +0x28 nombre */
#define RVA_PERMIS 0x1A8BC0u  /* (joueur) : l'arc peut-il s'afficher (menus, scènes...) */
#define RVA_REPERES_SITE 0x1A8BC8u /* dans RVA_PERMIS : la question « World markers allumé ? » */
#define RVA_REPERES 0x1A8C60u
#define RVA_IMAGE 0x5360210u  /* (position) : visible à l'image */
#define RVA_COURBE 0x40F8790u       /* (niveau, 1) : la courbe du jeu, pour les chevrons ; l'arc, lui, reçoit le niveau brut */
#define RVA_MARQUE_SITE 0x224E2D3u /* la flèche au-dessus d'une tête demande ici sa valeur */
#define RVA_OPACITE_SITE 0x224E2E3u /* puis son opacité */
#define RVA_OPACITE 0x224E530u     /* (cible) : zéro pour qui n'est pas dans la liste du jeu, donc une flèche invisible */
#define RVA_MARQUE 0x224E500u      /* (cible) : réponse du jeu, zéro pour qui n'est pas de sa liste */
#define RVA_LIEU 0x4DC3790u   /* (position brute, position) */
#define RVA_ANGLE 0x1A9F70u   /* (position) : radians */
#define RVA_POLICE 0x52B2CB0u /* (indice de la personne) : bleu ou ambre */
#define RVA_PRENDRE 0x1AC460u /* (arc, place) */
#define RVA_MONTRER 0x1A9FC0u /* (arc, place, police, 0, valeur, degrés) */
#define RVA_RENDRE 0x1ABE20u  /* (arc, place) */
#define RVA_PED 0x526E340u
/* Zones interdites du jeu. Chaque personne a sa fiche d'accès (0x4FC0590) ; le jeu l'interroge en 0x1141C0 (fiche, zone, sorte, large,
 * &position) et 0x1523E40 (fiche, sorte, &position), une position nulle voulant dire « là où elle est ». Bonne tenue au bon endroit (le
 * script le dit) : pour la fiche du joueur, et elle seule, on présente une position hors de toute zone.
 * La fiche porte aussi la liste des zones où la personne se trouve (tables à +0x1E0 et +0x1F0), tenue par le jeu selon ses propres
 * contours. On la donne au script (« undercover.zones »), qui répond zone par zone : "acces":"<n>;<mode>;<zone>,-<zone>,..." ;
 * mode 0 : rien ; 1 : zones nommées ouvertes, et les inconnues aussi ; 2 : zones nommées seulement ; « - » : fermée. */
#define RVA_ZONE 0x1141C0u
#define RVA_ZONES 0x1523E40u
#define RVA_VERROU 0x4B40u     /* (verrou) : prendre, réentrant */
#define RVA_LACHER 0x4D9DAB0u
#define VERROU 0xA945300u      /* celui que le jeu prend pour lire les fiches */
#define RVA_FICHE 0x4FC0590u /* (indice de la personne) : sa fiche d'accès, simple lecture */
#define ARC 0x74F8B20u    /* données : l'arc, le joueur, les personnes, la durée de l'image */
#define JOUEUR 0xAB56E38u
#define PERSONNES 0xABB6918u
#define DUREE 0xABBEF4Cu
#define PLACES 16u
#define LIBRE 0xFFFFFFFFu
#define PI 3.14159265f
/* La flèche du jeu au-dessus d'une tête (« threat indicator », réglage World markers). Le jeu la crée, la tient et l'enlève avec ces trois
 * fonctions, à partir de la fiche d'un témoin ; nous les appelons avec une fiche à nous, au même moment que lui. La native des marques ne
 * suffisait pas : elle ne pose pas le drapeau que le jeu met sur la personne. */
#define RVA_CREER 0x1AC860u  /* (fiche) */
#define RVA_TENIR 0x1ABBD0u  /* (fiche, 1) : couleur, alerte */
#define RVA_ENLEVER 0x7DD010u /* (fiche) */
#define HEURE 0xABBEF40u     /* données : millisecondes du jeu */
/* Repères posés dans le monde : à chaque image, le jeu refait la liste de chaque vue (un bit par marque), puis cette fonction l'arrête et
 * additionne les comptes. Juste avant, nous n'y laissons que ces flèches et les témoins. Vues du jeu (0x427C60) : 0 mini-carte, 1 carte,
 * 2 monde, 3 boussole ; seule la 2 est touchée. (Avant 0.7.2, nous triions par erreur la copie de l'image d'avant.) */
#define RVA_FIN 0x10C0FD0u       /* (tenancier des marques) */
#define VUE_MONDE 0xCD8u
#define COMPTE_MONDE 0x1020u     /* remis à zéro à chaque image ; les comptes des équipes s'y ajoutent ensuite */
#define VUE_OCTETS 0x1A0u
#define MARQUES 0x7BC6828u
#define BASE_MENACE 0x94B56F02u  /* BLIP_STYLE_THREAT_INDICATOR */
#define STYLES_VISE 0x4D535400u  /* styles ajoutés par les scripts : un numéro de place ; celui de l'icône « Witness » nous est donné par le script */
#define EST_ROLE(f) ((f) == 0xA0ED772Au || (f) == 0xE793A75Au || (f) == 0x318C617Cu) /* COP, COP_PERSISTENT, ENEMY : un témoin policier garde son rond hors du monde */
/* Invites du jeu (PICK UP, et celles de nos mods) : elles passent par la même liste. BLIP_STYLE_INTERACTION_CIRCLE, sa version
 * indisponible, et l'objet à prendre. Les masquer faisait disparaître toutes les invites. */
#define EST_INVITE(f) ((f) == 0x4A05FDF3u || (f) == 0x21808E98u || (f) == 0xE6E765A4u)
#define NT 48
static const struct { uint32_t rva; uint8_t code[12]; } SIGNES[] = {
    {0x1A7A8C, {0x48, 0x89, 0xF9, 0xE8, 0x7C, 0x05, 0x00, 0x00, 0x48, 0x89, 0xF9, 0xE8}},
    {RVA_TEMOINS, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}},
    {RVA_PERMIS, {0x56, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x89, 0xCE, 0xE8, 0x93, 0x00, 0x00}},
    {RVA_IMAGE, {0x56, 0x48, 0x83, 0xEC, 0x50, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {RVA_LIEU, {0xC5, 0xF9, 0x6F, 0x01}},
    {RVA_ANGLE, {0x56, 0x48, 0x83, 0xEC, 0x40, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {RVA_POLICE, {0x56, 0x48, 0x83, 0xEC, 0x20, 0x89, 0xCE, 0xE8, 0xC4, 0x35, 0xC4, 0xFF}},
    {RVA_PRENDRE, {0x80, 0x79, 0x12, 0x00, 0x75, 0x51, 0xC5, 0xFA, 0x10, 0x41, 0x08, 0xC4}},
    {RVA_MONTRER, {0x48, 0x83, 0xEC, 0x18, 0xC5, 0xF8, 0x29, 0x34, 0x24, 0x83, 0xFA, 0x0F}},
    {RVA_RENDRE, {0x8B, 0x02, 0x48, 0x83, 0xF8, 0x0F, 0x77, 0x30, 0x4C, 0x8D, 0x04, 0x80}},
    {RVA_PED, {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8}},
};
#define MS __attribute__((ms_abi))
typedef bool(MS *fn_permis)(uint64_t);
typedef bool(MS *fn_image)(const float *);
typedef void(MS *fn_lieu)(const float *, float *);
typedef float(MS *fn_angle)(const float *);
typedef uint8_t(MS *fn_police)(uint32_t);
typedef void(MS *fn_place)(uint64_t, uint32_t *);
typedef void(MS *fn_montrer)(uint64_t, uint32_t, uint8_t, uint8_t, float, float);
typedef void *(__attribute__((ms_abi)) *fn_ped)(const uint64_t *);

typedef struct { uint64_t h[2]; float but, vu; } suivi_t;
static const pengvin_host_api_t *hote;
static suivi_t suivis[MAX];
static int n_suivis;
static uint64_t peds[MAX];     /* lus par le crochet */
static uint32_t valeurs[MAX];  /* flottants, idem */
static uint32_t demandes;      /* bit i : l'arc de la personne n° i est à l'écran */
static bool branche;
static char donnees[4200];
static struct timespec vu;
static bool premiere = true;
static double age, attente, battement = 5;
static char derniers[MAX * 33 + 1];

/* Nos places dans l'arc ; touchées par le crochet seulement. */
static struct { uint64_t ped; uint32_t place; float angle; } arcs[MAX];
static uint64_t arc_vu;
static uint64_t toujours = 1;
static int occupe;
static uint64_t acces;   /* 1 : tenue à sa place */
static uint32_t reponses; /* questions du jeu détournées */
static uint32_t limites;  /* dont : posées alors que la fiche ne porte encore aucune zone */
static bool acces_ok;
static double acces_age = 1e9, acces_note;
static long acces_n = -1;
static uint64_t acces_mode;
static _Alignas(16) float ailleurs[4] = {-19000.0f, -19000.0f, 3000.0f, 0.0f};

#define F(type, rva) ((type)(hote->title_base + (rva)))
#define LIRE(type, a) (*(const type *)(a))

static void rendre(uint64_t arc, int i) {
    if (arcs[i].place < PLACES) F(fn_place, RVA_RENDRE)(arc, &arcs[i].place);
    arcs[i].place = LIBRE;
    arcs[i].ped = 0;
}

/* Nos flèches ; touchées par le crochet seulement. */
static _Alignas(16) struct { uint8_t f[0x100]; uint64_t ped; } marques[MAX];
static bool creer_ok;
static uint32_t n_creees, style_temoin;
static uint64_t vus_jeu[NT]; /* la liste de témoins du jeu : leurs repères restent */
typedef void(MS *fn_fiche1)(void *);
typedef void(MS *fn_fiche2)(void *, uint32_t);

/* Référence d'une personne, comme le jeu la range dans ses fiches. */
static uint32_t reference(uint64_t ped) {
    const uint64_t t = LIRE(uint64_t, hote->title_base + PERSONNES);
    if (!t) return 0x1FFFF;
    const uint64_t base = LIRE(uint64_t, t), gens = LIRE(uint64_t, t + 0x28);
    const uint32_t taille = LIRE(uint32_t, t + 8);
    if (!base || !gens || !taille || ped < base || (ped - base) % taille) return 0x1FFFF;
    const uint64_t i = (ped - base) / taille;
    if (i >= LIRE(uint32_t, t + 0xC) || i >= 0x1FFFF) return 0x1FFFF;
    return (uint32_t)i | (LIRE(uint32_t, gens + 4 * i) & 0x7FE0000u);
}
static void oublier(int i) {
    if (marques[i].f[0x92] & 4) F(fn_fiche1, RVA_ENLEVER)(marques[i].f);
    memset(&marques[i], 0, sizeof marques[i]);
}
/* Le jeu a-t-il sa propre flèche sur cette personne ? */
static bool deja_flechee(uint64_t liste, uint64_t ped) {
    const uint64_t t = LIRE(uint64_t, hote->title_base + PERSONNES), fiches = LIRE(uint64_t, liste + 0x20);
    const uint16_t n = LIRE(uint16_t, liste + 0x28);
    if (!t || !fiches) return false;
    for (uint16_t i = 0; i < n; i++) {
        const uint64_t f = LIRE(uint64_t, fiches + 8u * i);
        if (f && (LIRE(uint8_t, f + 0x92) & 4)
            && LIRE(uint64_t, t) + (uint64_t)(LIRE(uint32_t, f + 0x20) & 0x1FFFF) * LIRE(uint32_t, t + 8) == ped) return true;
    }
    return false;
}
static void tenir_fleche(uint64_t liste, int i, uint64_t p, float v, bool visible) {
    if (marques[i].ped && marques[i].ped != p) oublier(i);
    if (!p) return;
    if (deja_flechee(liste, p)) { /* la sienne remplace la nôtre : elle est à lui, on n'y touche plus */
        memset(&marques[i], 0, sizeof marques[i]);
        return;
    }
    if (!visible || v <= 0) {
        if (marques[i].ped) oublier(i);
        return;
    }
    uint8_t *f = marques[i].f;
    if (!marques[i].ped) {
        const uint32_t ref = reference(p), libre = LIBRE;
        if (ref == 0x1FFFF) return;
        memcpy(f + 0x20, &ref, 4);
        memcpy(f + 0x8C, &libre, 4);
        marques[i].ped = p;
    }
    if (v >= 0.995f && !(f[0x91] & 0x40)) { /* certain : la couleur d'alerte du jeu */
        memcpy(f + 0x7C, (const void *)(hote->title_base + HEURE), 4);
        f[0x91] |= 0x40;
    } else if (v < 0.9f) f[0x91] &= (uint8_t)~0x40;
    if (f[0x92] & 4) F(fn_fiche2, RVA_TENIR)(f, 1);
    else {
        F(fn_fiche1, RVA_CREER)(f);
        if (f[0x92] & 4) __atomic_add_fetch(&n_creees, 1, __ATOMIC_RELAXED);
    }
}
static void noter_temoins(uint64_t liste) {
    const uint64_t t = LIRE(uint64_t, hote->title_base + PERSONNES), fiches = LIRE(uint64_t, liste + 0x20);
    const uint16_t n = fiches && t ? LIRE(uint16_t, liste + 0x28) : 0;
    for (uint16_t i = 0; i < NT; i++) {
        uint64_t p = 0;
        if (i < n) {
            const uint64_t f = LIRE(uint64_t, fiches + 8u * i);
            const uint32_t k = f ? LIRE(uint32_t, f + 0x20) & 0x1FFFF : 0x1FFFF;
            if (k != 0x1FFFF) p = LIRE(uint64_t, t) + (uint64_t)k * LIRE(uint32_t, t + 8);
        }
        __atomic_store_n(&vus_jeu[i], p, __ATOMIC_RELAXED);
    }
}

/* Le jeu montre-t-il déjà l'arc de cette personne ? */
static bool deja_montre(uint64_t liste, uint64_t ped) {
    const uint64_t t = LIRE(uint64_t, hote->title_base + PERSONNES), fiches = LIRE(uint64_t, liste + 0x20);
    const uint16_t n = LIRE(uint16_t, liste + 0x28);
    if (!t || !fiches) return false;
    for (uint16_t i = 0; i < n; i++) {
        const uint64_t f = LIRE(uint64_t, fiches + 8u * i);
        if (!f || LIRE(uint32_t, f + 0x8C) >= PLACES) continue;
        if (LIRE(uint64_t, t) + (uint64_t)(LIRE(uint32_t, f + 0x20) & 0x1FFFF) * LIRE(uint32_t, t + 8) == ped) return true;
    }
    return false;
}

static void apres(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    const uint64_t liste = r->rdi, joueur = LIRE(uint64_t, hote->title_base + JOUEUR);
    const uint64_t arc = LIRE(uint64_t, hote->title_base + ARC);
    if (!liste || !joueur || !arc || LIRE(uint64_t, liste + 8) != joueur) return;
    if (__atomic_exchange_n(&occupe, 1, __ATOMIC_ACQUIRE)) return;
    if (arc != arc_vu) { /* interface refaite : nos places n'existent plus */
        arc_vu = arc;
        for (int i = 0; i < MAX; i++) arcs[i].place = LIBRE, arcs[i].ped = 0;
    }
    noter_temoins(liste);
    int permis = -1;
    for (int i = 0; i < MAX; i++) {
        const uint64_t p = __atomic_load_n(&peds[i], __ATOMIC_ACQUIRE);
        const uint32_t brut = __atomic_load_n(&valeurs[i], __ATOMIC_RELAXED);
        float v;
        memcpy(&v, &brut, 4);
        if (arcs[i].ped && arcs[i].ped != p) rendre(arc, i);
        if (!p || LIRE(uint8_t, p + 0x30) != 3) { /* 3 : une personne */
            if (creer_ok) tenir_fleche(liste, i, 0, 0, false);
            continue;
        }
        if (permis < 0) permis = F(fn_permis, RVA_PERMIS)(joueur);
        _Alignas(16) float ici[4], lieu[4];
        memcpy(ici, (const void *)(p + 0x70), 16);
        const bool a_l_image = F(fn_image, RVA_IMAGE)(ici);
        if (creer_ok) tenir_fleche(liste, i, p, v, a_l_image); /* à l'image : la flèche ; hors de l'image : l'arc */
        if (!permis || v <= 0 || a_l_image || deja_montre(liste, p)) {
            rendre(arc, i);
            continue;
        }
        memcpy(ici, (const void *)(p + 0x70), 16);
        F(fn_lieu, RVA_LIEU)(ici, lieu);
        const float a = F(fn_angle, RVA_ANGLE)(lieu);
        if (!(a >= -7 && a <= 7)) continue;
        if (arcs[i].place >= PLACES) {
            F(fn_place, RVA_PRENDRE)(arc, &arcs[i].place);
            if (arcs[i].place >= PLACES) continue;
            arcs[i].ped = p;
            arcs[i].angle = a;
        } else { /* comme le jeu : six radians par seconde au plus, par le plus court chemin */
            const float pas = 6 * LIRE(float, hote->title_base + DUREE);
            float e = a - arcs[i].angle;
            while (e > PI) e -= 2 * PI;
            while (e < -PI) e += 2 * PI;
            arcs[i].angle += e > pas ? pas : e < -pas ? -pas : e;
            if (arcs[i].angle > PI) arcs[i].angle -= 2 * PI;
            if (arcs[i].angle < -PI) arcs[i].angle += 2 * PI;
        }
        F(fn_montrer, RVA_MONTRER)(arc, arcs[i].place, F(fn_police, RVA_POLICE)(LIRE(uint32_t, p + 0x9C)), v >= 0.995f, v,
                                   arcs[i].angle * 57.2957764f + 90);
        __atomic_or_fetch(&demandes, 1u << i, __ATOMIC_RELAXED);
    }
    __atomic_store_n(&occupe, 0, __ATOMIC_RELEASE);
}

/* La flèche du jeu au-dessus d'une personne (r13 : la marque, +0xB0 : sa cible). Pour les nôtres, notre valeur ; les autres gardent celle
 * du jeu. Les compteurs disent au journal si le jeu dessine bien nos marques. */
typedef uint64_t(MS *fn_cible)(uint64_t);
typedef float(MS *fn_courbe)(float, uint8_t);
static bool courbe_ok;
static uint32_t fleches, fleches_nous, n_opaques;
static int notre(const pengvin_regs_t *r) {
    const uint64_t o = r->r13 ? LIRE(uint64_t, r->r13 + 0xB0) : 0;
    if (!o) return -1;
    const uint64_t p = ((fn_cible)LIRE(uint64_t, LIRE(uint64_t, o) + 0xB8))(o); /* comme la fonction du jeu */
    for (int i = 0; p && i < MAX; i++)
        if (__atomic_load_n(&peds[i], __ATOMIC_ACQUIRE) == p) return i;
    return -1;
}
static void fleche(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    __atomic_add_fetch(&fleches, 1, __ATOMIC_RELAXED);
    const int i = notre(r);
    if (i < 0) return;
    const uint32_t brut = __atomic_load_n(&valeurs[i], __ATOMIC_RELAXED);
    float v;
    memcpy(&v, &brut, 4);
    if (courbe_ok) v = F(fn_courbe, RVA_COURBE)(v, 1); /* comme le jeu */
    memcpy(&r->xmm[0][0], &v, 4);
    __atomic_add_fetch(&fleches_nous, 1, __ATOMIC_RELAXED);
}
static void opacite(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    const int i = notre(r);
    const float un = 1;
    if (i < 0 || !__atomic_load_n(&valeurs[i], __ATOMIC_RELAXED)) return;
    memcpy(&r->xmm[0][0], &un, 4);
    if (!__atomic_exchange_n(&n_opaques, 1, __ATOMIC_RELAXED)) LOG(hote, PENGVIN_LOG_INFO, "flèche : rendue visible");
}

/* Croix bas tenue : le jeu montre exprès tous ses repères dans le monde ; on les lui laisse, et encore un peu après.
 * Un appui bref, ou avec Rond, L1 ou R1 (Rond + croix bas : s'allonger), ne compte pas. */
#define APPUI_MS 200
#define RESTE_MS 1500
static int64_t bas_depuis[8], montre_jusque;
static uint32_t n_montres;
static int64_t maintenant(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static uint32_t manette(uintptr_t u, uint32_t place, bool la, pengvin_pad_t *pad) {
    (void)u;
    if (place >= 8) return 0;
    if (!la || !pad || !(pad->buttons & PENGVIN_PAD_DPAD_DOWN) || pad->buttons & (PENGVIN_PAD_B | PENGVIN_PAD_LEFT_SHOULDER | PENGVIN_PAD_RIGHT_SHOULDER)) {
        bas_depuis[place] = 0;
        return 0;
    }
    const int64_t t = maintenant();
    if (!bas_depuis[place]) bas_depuis[place] = t;
    if (t - bas_depuis[place] < APPUI_MS) return 0;
    if (__atomic_exchange_n(&montre_jusque, t + RESTE_MS, __ATOMIC_RELAXED) < t) __atomic_add_fetch(&n_montres, 1, __ATOMIC_RELAXED);
    return 0;
}

/* Avant l'arrêt des listes (rcx : le tenancier des marques). */
static uint32_t caches, gardes;
/* Pour le journal : les styles de repères rencontrés ici, et ce qu'on en a fait. Écrits une fois chacun. */
#define NS 64
static uint32_t styles_vus[NS], n_styles, styles_dits;
static uint8_t styles_gardes[NS];
static void noter_style(uint32_t f, bool garde) {
    const uint32_t n = __atomic_load_n(&n_styles, __ATOMIC_RELAXED);
    for (uint32_t i = 0; i < n; i++)
        if (styles_vus[i] == f && styles_gardes[i] == garde) return;
    if (n >= NS) return;
    styles_vus[n] = f;
    styles_gardes[n] = garde;
    __atomic_store_n(&n_styles, n + 1, __ATOMIC_RELEASE);
}
static void copie(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    if (__atomic_load_n(&montre_jusque, __ATOMIC_RELAXED) > maintenant()) return;
    const uint64_t t = LIRE(uint64_t, hote->title_base + MARQUES);
    if (!r->rcx || !t) return;
    const uint64_t base = LIRE(uint64_t, t);
    const uint32_t taille = LIRE(uint32_t, t + 8), total = LIRE(uint32_t, t + 0xC);
    if (!base || taille != 0x150) return;
    uint32_t *mots = (uint32_t *)(r->rcx + VUE_MONDE), nc = 0, ng = 0;
    for (uint32_t m = 0; m < VUE_OCTETS / 4; m++) {
        for (uint32_t reste = mots[m]; reste; reste &= reste - 1) {
            const uint32_t b = (uint32_t)__builtin_ctz(reste), i = m * 32 + b;
            bool garder = false;
            uint32_t style = 0;
            if (i < total) {
                const uint64_t q = base + (uint64_t)i * taille;
                const uint32_t f = LIRE(uint32_t, q + 0x88);
                style = f;
                garder = f == BASE_MENACE || EST_INVITE(f) || (f & 0xFFFFFF00u && f == __atomic_load_n(&style_temoin, __ATOMIC_RELAXED));
                const uint64_t o = garder || EST_ROLE(f) ? 0 : LIRE(uint64_t, q + 0xB0);
                if (o) {
                    const uint64_t p = ((fn_cible)LIRE(uint64_t, LIRE(uint64_t, o) + 0xB8))(o);
                    for (int k = 0; p && k < NT && !garder; k++) garder = __atomic_load_n(&vus_jeu[k], __ATOMIC_RELAXED) == p;
                }
            }
            noter_style(style, garder);
            if (garder) ng++;
            else {
                mots[m] &= ~(1u << b);
                nc++;
            }
        }
    }
    *(int32_t *)(r->rcx + COMPTE_MONDE) -= (int32_t)nc; /* le total du jeu tombe juste */
    __atomic_store_n(&caches, nc, __ATOMIC_RELAXED);
    __atomic_store_n(&gardes, ng, __ATOMIC_RELAXED);
}

typedef uint64_t(MS *fn_fiche)(uint32_t);
typedef void(MS *fn_verrou)(uint64_t);
#define NZ 16
#define NC 512
static uint32_t ici[NZ];          /* zones où se trouve le joueur, vues par le crochet */
static uint32_t n_ici;
static uint32_t connues[NC];      /* réponses du script : ouvertes, puis fermées */
static uint32_t n_ouvertes, n_connues;
static int occupe_zones;

static bool ouverte(uint32_t zone, uint64_t mode) {
    const uint32_t a = __atomic_load_n(&n_ouvertes, __ATOMIC_ACQUIRE), b = __atomic_load_n(&n_connues, __ATOMIC_ACQUIRE);
    for (uint32_t i = 0; i < b && i < NC; i++) if (__atomic_load_n(&connues[i], __ATOMIC_RELAXED) == zone) return i < a;
    return mode == 1;
}
/* Une table du jeu : groupes de 16, un octet d'état par case (0x80 : vide). */
static uint32_t relever(uint64_t table, uint32_t groupe, uint32_t pas, uint32_t *z, uint32_t n) {
    const uint32_t g = LIRE(uint32_t, table);
    const uint64_t t = LIRE(uint64_t, table + 8);
    if (t < 0x10000 || g > 64) return n;
    for (uint32_t i = 0; i < g; i++)
        for (uint32_t k = 0; k < 16; k++)
            if (!(LIRE(uint8_t, t + (uint64_t)i * groupe + k) & 0x80) && n < NZ) z[n++] = LIRE(uint32_t, t + (uint64_t)i * groupe + 16 + k * pas);
    return n;
}
static uint32_t zones_de(uint64_t fiche, uint32_t *z) {
    F(fn_verrou, RVA_VERROU)(hote->title_base + VERROU);
    uint32_t n = relever(fiche + 0x1E0, 0x1B10, 0x1B0, z, 0);
    n = relever(fiche + 0x1F0, 0x390, 0x38, z, n);
    F(fn_verrou, RVA_LACHER)(hote->title_base + VERROU);
    return n;
}

static bool est_joueur(uint64_t fiche) {
    const uint64_t j = LIRE(uint64_t, hote->title_base + JOUEUR);
    if (!fiche || j < 0x10000 || F(fn_fiche, RVA_FICHE)(LIRE(uint32_t, j + 0x9C)) != fiche) return false;
    return true;
}
static void avant_zone(uintptr_t u, pengvin_regs_t *r) { /* cinquième argument : sur la pile */
    (void)u;
    const uint64_t mode = __atomic_load_n(&acces, __ATOMIC_ACQUIRE);
    if (!mode || !est_joueur(r->rcx) || !ouverte((uint32_t)r->rdx, mode)) return;
    *(uint64_t *)(r->rsp + 0x28) = (uint64_t)(uintptr_t)ailleurs;
    __atomic_add_fetch(&reponses, 1, __ATOMIC_RELAXED);
}
static void avant_zones(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    if (!est_joueur(r->rcx)) return;
    uint32_t z[NZ];
    const uint32_t n = zones_de(r->rcx, z);
    if (!__atomic_exchange_n(&occupe_zones, 1, __ATOMIC_ACQUIRE)) {
        for (uint32_t i = 0; i < n; i++) __atomic_store_n(&ici[i], z[i], __ATOMIC_RELAXED);
        __atomic_store_n(&n_ici, n, __ATOMIC_RELEASE);
        __atomic_store_n(&occupe_zones, 0, __ATOMIC_RELEASE);
    }
    const uint64_t mode = __atomic_load_n(&acces, __ATOMIC_ACQUIRE);
    /* À la limite (rue et cour, cour et hall), la position est déjà dans la zone et la fiche encore vide : un seul regard à cet instant
     * suffisait à vous faire repérer. Près d'un lieu de la tenue, on répond donc déjà ; une zone fermée l'est dès qu'elle est sur la fiche. */
    if (!mode || (!n && mode != 1)) return;
    if (!n) __atomic_add_fetch(&limites, 1, __ATOMIC_RELAXED);
    for (uint32_t i = 0; i < n; i++) if (!ouverte(z[i], mode)) return; /* une seule zone fermée suffit : intrusion */
    r->r8 = (uint64_t)(uintptr_t)ailleurs;
    __atomic_add_fetch(&reponses, 1, __ATOMIC_RELAXED);
}

static int chiffre(char c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

static void vider(void) {
    for (int i = 0; i < MAX; i++) __atomic_store_n(&peds[i], 0, __ATOMIC_RELEASE);
    n_suivis = 0;
}

/* Ouvertes d'abord, fermées ensuite. Réécrit seulement si la réponse a changé. */
static void apprendre(const char *t) {
    static char avant[8192];
    size_t l = strcspn(t, "\"");
    if (l >= sizeof avant) l = sizeof avant - 1;
    if (strlen(avant) == l && !memcmp(avant, t, l)) return;
    memcpy(avant, t, l);
    avant[l] = 0;
    uint32_t n = 0, o = 0;
    static uint32_t neuf[NC];
    for (int passe = 0; passe < 2; passe++) {
        for (const char *q = avant; *q && n < NC;) {
            const bool ferme = *q == '-';
            char *fin;
            const uint32_t z = (uint32_t)strtoul(q + ferme, &fin, 16);
            if (fin == q + ferme) break;
            if (ferme == (passe == 1)) neuf[n++] = z;
            q = *fin == ',' ? fin + 1 : fin;
        }
        if (!passe) o = n;
    }
    __atomic_store_n(&n_connues, 0, __ATOMIC_RELEASE);
    __atomic_store_n(&n_ouvertes, 0, __ATOMIC_RELEASE);
    for (uint32_t i = 0; i < n; i++) __atomic_store_n(&connues[i], neuf[i], __ATOMIC_RELAXED);
    __atomic_store_n(&n_ouvertes, o, __ATOMIC_RELEASE);
    __atomic_store_n(&n_connues, n, __ATOMIC_RELEASE);
}

static void lire(void) {
    struct stat st;
    if (!donnees[0] || stat(donnees, &st)) return;
    if (st.st_mtim.tv_sec == vu.tv_sec && st.st_mtim.tv_nsec == vu.tv_nsec) return;
    vu = st.st_mtim;
    static char f[65536];
    const int d = open(donnees, O_RDONLY | O_CLOEXEC);
    if (d < 0) return;
    const ssize_t n = read(d, f, sizeof f - 1);
    close(d);
    if (n <= 0) return;
    f[n] = 0;
    const char *q = strstr(f, "\"acces\":\"");
    if (q) {
        char *fin;
        const long k = strtol(q + 9, &fin, 10);
        if (k != acces_n && *fin == ';') {
            acces_n = k;
            if (!premiere) {
                acces_mode = fin[1] == '1' ? 1 : fin[1] == '2' ? 2 : 0;
                acces_age = acces_mode ? 0 : 1e9;
                if (acces_mode) apprendre(fin[2] == ';' ? fin + 3 : "");
            }
        }
    }
    q = strstr(f, "\"temoin\":\""); /* "s<numéro>" */
    if (q && q[10] == 's') {
        const uint32_t v = (uint32_t)strtoul(q + 11, NULL, 10);
        __atomic_store_n(&style_temoin, (v & 0xFFFFFF00u) == STYLES_VISE ? v : 0, __ATOMIC_RELAXED);
    }
    if (premiere) { /* écrit avant ce lancement : ces personnages n'existent plus */
        premiere = false;
        return;
    }
    const char *p = strstr(f, "\"jauge\":\"");
    if (!p || !(p = strchr(p + 9, ';'))) return;
    p++;
    suivi_t neuf[MAX];
    int k = 0;
    while (k < MAX) {
        uint8_t o[17];
        int i = 0;
        for (; i < 17 && chiffre(p[2 * i]) >= 0 && chiffre(p[2 * i + 1]) >= 0; i++)
            o[i] = (uint8_t)(chiffre(p[2 * i]) << 4 | chiffre(p[2 * i + 1]));
        if (i < 17) break;
        p += 34;
        memcpy(neuf[k].h, o, 16);
        neuf[k].but = o[16] >= 100 ? 1.0f : (float)o[16] / 100.0f;
        neuf[k].vu = 0;
        for (int j = 0; j < n_suivis; j++) if (!memcmp(suivis[j].h, neuf[k].h, 16)) neuf[k].vu = suivis[j].vu;
        k++;
    }
    memcpy(suivis, neuf, (size_t)k * sizeof *neuf);
    n_suivis = k;
    age = 0;
}

static void prevenir(const char *qui) {
    char json[512];
    const int n = snprintf(json, sizeof json, "{\"name\":\"undercover.jauge\",\"payload\":{\"branche\":%s,\"vus\":\"%s\"}}",
                           branche ? "true" : "false", qui);
    if (n > 0 && n < (int)sizeof json)
        hote->events.emit(hote->events.ctx, PENGVIN_UTF8_LIT("vise:emit_event"),
                          (pengvin_utf8_t){(const uint8_t *)json, (size_t)n}, 0);
}

/* Au script, dès qu'elles changent, et de temps en temps s'il a été rechargé. */
static void dire_zones(double dt) {
    static char dites[NZ * 9 + 1] = "?";
    static double silence;
    char t[NZ * 9 + 1] = "", json[256];
    const uint32_t n = __atomic_load_n(&n_ici, __ATOMIC_ACQUIRE);
    size_t k = 0;
    for (uint32_t i = 0; i < n && i < NZ; i++) k += (size_t)snprintf(t + k, sizeof t - k, "%08X,", __atomic_load_n(&ici[i], __ATOMIC_RELAXED));
    silence += dt;
    if (!strcmp(t, dites) && silence < 3) return;
    strcpy(dites, t);
    silence = 0;
    const int l = snprintf(json, sizeof json, "{\"name\":\"undercover.zones\",\"payload\":{\"ids\":\"%s\"}}", t);
    if (l > 0 && l < (int)sizeof json)
        hote->events.emit(hote->events.ctx, PENGVIN_UTF8_LIT("vise:emit_event"), (pengvin_utf8_t){(const uint8_t *)json, (size_t)l}, 0);
}

static void tick(uintptr_t user, uint32_t frame, double dt, bool joueur_pret) {
    (void)user; (void)frame;
    age += dt;
    attente += dt;
    battement += dt;
    acces_age += dt;
    if (branche || acces_ok) lire();
    const uint64_t droit = acces_ok && joueur_pret && acces_age < PERIME ? acces_mode : 0, avant = acces;
    __atomic_store_n(&acces, droit, __ATOMIC_RELEASE);
    if (acces_ok) dire_zones(dt);
    if (!droit != !avant) {
        if (droit) LOG(hote, PENGVIN_LOG_INFO, "accès : la tenue ouvre la zone");
        else LOG(hote, PENGVIN_LOG_INFO, "accès : fini");
    }
    if ((acces_note += dt) >= 5) {
        const uint32_t k = __atomic_exchange_n(&reponses, 0, __ATOMIC_RELAXED), v = __atomic_exchange_n(&limites, 0, __ATOMIC_RELAXED);
        acces_note = 0;
        const uint32_t fl = __atomic_exchange_n(&fleches, 0, __ATOMIC_RELAXED), fn = __atomic_exchange_n(&fleches_nous, 0, __ATOMIC_RELAXED);
        const uint32_t cr = __atomic_exchange_n(&n_creees, 0, __ATOMIC_RELAXED);
        static uint32_t dit_c, dit_g;
        const uint32_t vc = __atomic_load_n(&caches, __ATOMIC_RELAXED), vg = __atomic_load_n(&gardes, __ATOMIC_RELAXED);
        for (const uint32_t n = __atomic_load_n(&n_styles, __ATOMIC_ACQUIRE); styles_dits < n; styles_dits++) {
            char t[80];
            const int l = snprintf(t, sizeof t, "monde : style %08X %s", styles_vus[styles_dits], styles_gardes[styles_dits] ? "gardé" : "caché");
            hote->log(hote->ctx, PENGVIN_LOG_INFO, (pengvin_utf8_t){(const uint8_t *)t, (size_t)l});
        }
        const uint32_t nm = __atomic_exchange_n(&n_montres, 0, __ATOMIC_RELAXED);
        if (nm) LOG(hote, PENGVIN_LOG_INFO, "monde : croix bas tenue, tous les repères du jeu rendus");
        if (n_suivis || cr || vc != dit_c || vg != dit_g) {
            dit_c = vc;
            dit_g = vg;
            char t[200];
            const int l = snprintf(t, sizeof t, "flèche : %u dessin(s) en 5 s, dont %u pour nos %d personne(s) ; %u créée(s) ; monde : %u repère(s) gardé(s), %u caché(s)",
                                   fl, fn, n_suivis, cr, __atomic_load_n(&gardes, __ATOMIC_RELAXED), __atomic_load_n(&caches, __ATOMIC_RELAXED));
            hote->log(hote->ctx, PENGVIN_LOG_INFO, (pengvin_utf8_t){(const uint8_t *)t, (size_t)l});
        }
        if (k) {
            char t[96];
            const int l = snprintf(t, sizeof t, "accès : %u question(s) du jeu en 5 s, dont %u sans zone sur la fiche", k, v);
            hote->log(hote->ctx, PENGVIN_LOG_INFO, (pengvin_utf8_t){(const uint8_t *)t, (size_t)l});
        }
    }
    if (branche) {
        if (!joueur_pret || age > PERIME) vider();
        for (int i = 0; i < MAX; i++) {
            uint64_t p = 0;
            if (i < n_suivis) {
                _Alignas(16) uint64_t h[2] = {suivis[i].h[0], suivis[i].h[1]};
                p = (uint64_t)((fn_ped)(hote->title_base + RVA_PED))(h);
                const float pas = VITE * (float)dt, e = suivis[i].but - suivis[i].vu;
                suivis[i].vu += e > pas ? pas : e < -pas ? -pas : e;
                uint32_t v;
                memcpy(&v, &suivis[i].vu, 4);
                __atomic_store_n(&valeurs[i], v, __ATOMIC_RELAXED);
            }
            __atomic_store_n(&peds[i], p, __ATOMIC_RELEASE);
        }
    }
    if (attente < 0.4) return;
    attente = 0;
    char qui[sizeof derniers] = "";
    const uint32_t m = __atomic_exchange_n(&demandes, 0, __ATOMIC_ACQ_REL);
    size_t k = 0;
    for (int i = 0; i < n_suivis; i++) {
        if (!(m >> i & 1)) continue;
        const uint8_t *o = (const uint8_t *)suivis[i].h;
        for (int j = 0; j < 16; j++) k += (size_t)snprintf(qui + k, sizeof qui - k, "%02x", o[j]);
        qui[k++] = ',';
        qui[k] = 0;
    }
    if (strcmp(qui, derniers) || battement >= 5) {
        memcpy(derniers, qui, sizeof qui);
        battement = 0;
        prevenir(qui);
    }
}

static void arret(uintptr_t user) {
    (void)user;
    vider();
    __atomic_store_n(&acces, 0, __ATOMIC_RELEASE);
}

static bool est(uint32_t rva, const uint8_t *code, size_t n) {
    uint8_t l[32];
    return n <= sizeof l && hote->memory.read(hote->title_base + rva, l, n) && !memcmp(l, code, n);
}

static void brancher_acces(void) {
    static const uint8_t ZONE[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x58};
    static const uint8_t ZONES[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x38};
    static const uint8_t FICHE[] = {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x06, 0x00};
    static const uint8_t PRENDRE[] = {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28};
    static const uint8_t LACHER[] = {0x48, 0x8B, 0x01, 0xFF, 0x49, 0x10};
    if (hote->hooks.stage_entry && est(RVA_VERROU, PRENDRE, sizeof PRENDRE) && est(RVA_LACHER, LACHER, sizeof LACHER) && est(RVA_FICHE, FICHE, sizeof FICHE) && est(RVA_ZONE, ZONE, sizeof ZONE) && est(RVA_ZONES, ZONES, sizeof ZONES)) {
        acces_ok = hote->hooks.stage_entry(hote->hooks.ctx, hote->title_base + RVA_ZONE, ZONE, 6, avant_zone, NULL, 0, &toujours);
        if (acces_ok && !hote->hooks.stage_entry(hote->hooks.ctx, hote->title_base + RVA_ZONES, ZONES, 6, avant_zones, NULL, 0, &toujours))
            LOG(hote, PENGVIN_LOG_WARN, "accès : seconde question non branchée");
    }
    if (acces_ok) LOG(hote, PENGVIN_LOG_INFO, "accès : branché");
    else LOG(hote, PENGVIN_LOG_WARN, "accès : pas branché");
}

/* Le réglage « World markers » éteint cache aussi l'arc de méfiance. Ici seulement (permission de l'arc), on répond qu'il est allumé :
 * les autres repères du jeu gardent votre réglage, et l'arc ne vient toujours que si quelqu'un se méfie. */
static void reperes(uintptr_t u, pengvin_regs_t *r) {
    (void)u;
    r->rax |= 1;
}

static void brancher(void) {
    bool connu = hote->hooks.stage_call != NULL;
    for (size_t i = 0; connu && i < sizeof SIGNES / sizeof *SIGNES; i++) {
        size_t n = sizeof SIGNES[i].code;
        while (n && !SIGNES[i].code[n - 1]) n--; /* signes plus courts */
        connu = est(SIGNES[i].rva, SIGNES[i].code, n);
    }
    if (!connu) {
        LOG(hote, PENGVIN_LOG_WARN, "jauge : version du jeu inconnue, pas de jauge");
        return;
    }
    for (int i = 0; i < MAX; i++) arcs[i].place = LIBRE;
    branche = hote->hooks.stage_call(hote->hooks.ctx, hote->title_base + RVA_APPEL, hote->title_base + RVA_TEMOINS, NULL,
                                     apres, 0, &toujours, false);
    static const uint8_t REPERES[] = {0x8A, 0x05, 0x4A, 0x8C, 0xB8, 0x06, 0x24, 0x01, 0xC3}, APPEL[] = {0xE8, 0x93, 0x00, 0x00, 0x00};
    if (est(RVA_REPERES, REPERES, sizeof REPERES) && est(RVA_REPERES_SITE, APPEL, sizeof APPEL)
        && hote->hooks.stage_call(hote->hooks.ctx, hote->title_base + RVA_REPERES_SITE, hote->title_base + RVA_REPERES, NULL, reperes, 0, &toujours, false))
        LOG(hote, PENGVIN_LOG_INFO, "jauge : visible même sans World markers");
    else LOG(hote, PENGVIN_LOG_WARN, "jauge : World markers doit rester allumé");
    static const uint8_t SITE[] = {0xE8, 0x28, 0x02, 0x00, 0x00}, MARQUE[] = {0x48, 0x83, 0xEC, 0x28, 0x48, 0x8B, 0x01, 0xFF, 0x90, 0xB8};
    if (est(RVA_MARQUE_SITE, SITE, sizeof SITE) && est(RVA_MARQUE, MARQUE, sizeof MARQUE)
        && hote->hooks.stage_call(hote->hooks.ctx, hote->title_base + RVA_MARQUE_SITE, hote->title_base + RVA_MARQUE, NULL, fleche, 0, &toujours, false))
        LOG(hote, PENGVIN_LOG_INFO, "flèche : branchée");
    else LOG(hote, PENGVIN_LOG_WARN, "flèche : pas branchée");
    static const uint8_t COURBE[] = {0x84, 0xD2, 0x0F, 0x84, 0x45, 0x01, 0x00, 0x00, 0xC5, 0xFA, 0x10, 0x0D, 0xEC, 0x17, 0x06, 0x02};
    courbe_ok = est(RVA_COURBE, COURBE, sizeof COURBE);
    LOG(hote, courbe_ok ? PENGVIN_LOG_INFO : PENGVIN_LOG_WARN, courbe_ok ? "flèche : courbe du jeu" : "flèche : courbe du jeu non reconnue, niveau brut");
    static const uint8_t SITE2[] = {0xE8, 0x48, 0x02, 0x00, 0x00};
    if (est(RVA_OPACITE_SITE, SITE2, sizeof SITE2) && est(RVA_OPACITE, MARQUE, sizeof MARQUE)
        && hote->hooks.stage_call(hote->hooks.ctx, hote->title_base + RVA_OPACITE_SITE, hote->title_base + RVA_OPACITE, NULL, opacite, 0, &toujours, false))
        LOG(hote, PENGVIN_LOG_INFO, "flèche : opacité branchée");
    else LOG(hote, PENGVIN_LOG_WARN, "flèche : opacité pas branchée");
    static const uint8_t CREER[] = {0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xD8, 0x00, 0x00, 0x00, 0x48, 0x89, 0xCE, 0x8A, 0x89},
        TENIR[] = {0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28, 0x89, 0xD3, 0x8B, 0x51, 0x20, 0x48, 0x81, 0xFA},
        ENLEVER[] = {0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x8A, 0x99, 0x92, 0x00, 0x00, 0x00, 0x48, 0x89, 0xCE},
        FIN[] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0x01, 0x48, 0x89, 0xCE, 0xFF, 0x50, 0x48, 0x8B, 0x4E, 0x40};
    creer_ok = branche && est(RVA_CREER, CREER, sizeof CREER) && est(RVA_TENIR, TENIR, sizeof TENIR) && est(RVA_ENLEVER, ENLEVER, sizeof ENLEVER);
    if (creer_ok) LOG(hote, PENGVIN_LOG_INFO, "flèche : créée comme le jeu");
    else LOG(hote, PENGVIN_LOG_WARN, "flèche : fonctions du jeu non reconnues");
    if (est(RVA_FIN, FIN, sizeof FIN) && hote->hooks.stage_entry(hote->hooks.ctx, hote->title_base + RVA_FIN, FIN, 5, copie, NULL, 0, &toujours))
        LOG(hote, PENGVIN_LOG_INFO, "monde : seuls les flèches, les témoins et les invites restent");
    else LOG(hote, PENGVIN_LOG_WARN, "monde : repères laissés au jeu");
    if (branche) LOG(hote, PENGVIN_LOG_INFO, "jauge : branchée");
    else LOG(hote, PENGVIN_LOG_WARN, "jauge : branchement refusé, pas de jauge");
}

__attribute__((visibility("default")))
bool pengvin_mod_entry(const pengvin_host_api_t *h, pengvin_mod_callbacks_t *cb) {
    if (!h || !cb || h->abi_version != PENGVIN_MOD_ABI_VERSION || h->size < offsetof(pengvin_host_api_t, actions_ext)) return false;
    for (size_t i = 0; i < h->mod_dir.len; i++) { /* placé tel quel dans du JSON */
        const uint8_t c = h->mod_dir.data[i];
        if (c < 0x20 || c == '"' || c == '\\') {
            LOG(h, PENGVIN_LOG_ERROR, "chemin du mod non pris en charge");
            return false;
        }
    }
    char json[4096];
    const int n = h->mod_dir.len == 0 || h->mod_dir.len > 4000 ? -1
        : snprintf(json, sizeof json, "{\"dir\":\"%.*s/scripts\"}", (int)h->mod_dir.len, (const char *)h->mod_dir.data);
    if (n <= 0 || (size_t)n >= sizeof json) {
        LOG(h, PENGVIN_LOG_ERROR, "chemin du mod vide ou trop long");
        return false;
    }
    hote = h;
    snprintf(donnees, sizeof donnees, "%.*s/../.pengvin/data/vise/scripts/.data/infiltration.json", (int)h->mod_dir.len,
             (const char *)h->mod_dir.data);
    brancher();
    brancher_acces();
    if (!h->events.emit(h->events.ctx, PENGVIN_UTF8_LIT("vise:register_scripts"),
                        (pengvin_utf8_t){(const uint8_t *)json, (size_t)n}, 0)) {
        LOG(h, PENGVIN_LOG_ERROR, "VISE n'a pas pu être prévenu : scripts non chargés");
        return false;
    }
    cb->tick = tick;
    cb->shutdown = arret;
    cb->on_gamepad = manette;
    LOG(h, PENGVIN_LOG_INFO, "scripts confiés à VISE");
    return true;
}

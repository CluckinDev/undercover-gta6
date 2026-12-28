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
#define RVA_IMAGE 0x5360210u  /* (position) : visible à l'image */
#define RVA_LIEU 0x4DC3790u   /* (position brute, position) */
#define RVA_ANGLE 0x1A9F70u   /* (position) : radians */
#define RVA_POLICE 0x52B2CB0u /* (indice de la personne) : bleu ou ambre */
#define RVA_PRENDRE 0x1AC460u /* (arc, place) */
#define RVA_MONTRER 0x1A9FC0u /* (arc, place, police, 0, valeur, degrés) */
#define RVA_RENDRE 0x1ABE20u  /* (arc, place) */
#define RVA_PED 0x526E340u
#define ARC 0x74F8B20u    /* données : l'arc, le joueur, les personnes, la durée de l'image */
#define JOUEUR 0xAB56E38u
#define PERSONNES 0xABB6918u
#define DUREE 0xABBEF4Cu
#define PLACES 16u
#define LIBRE 0xFFFFFFFFu
#define PI 3.14159265f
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

#define F(type, rva) ((type)(hote->title_base + (rva)))
#define LIRE(type, a) (*(const type *)(a))

static void rendre(uint64_t arc, int i) {
    if (arcs[i].place < PLACES) F(fn_place, RVA_RENDRE)(arc, &arcs[i].place);
    arcs[i].place = LIBRE;
    arcs[i].ped = 0;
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
    int permis = -1;
    for (int i = 0; i < MAX; i++) {
        const uint64_t p = __atomic_load_n(&peds[i], __ATOMIC_ACQUIRE);
        const uint32_t brut = __atomic_load_n(&valeurs[i], __ATOMIC_RELAXED);
        float v;
        memcpy(&v, &brut, 4);
        if (arcs[i].ped && arcs[i].ped != p) rendre(arc, i);
        if (!p || LIRE(uint8_t, p + 0x30) != 3) continue; /* 3 : une personne */
        if (permis < 0) permis = F(fn_permis, RVA_PERMIS)(joueur);
        _Alignas(16) float ici[4], lieu[4];
        memcpy(ici, (const void *)(p + 0x70), 16);
        if (!permis || v <= 0 || F(fn_image, RVA_IMAGE)(ici) || deja_montre(liste, p)) {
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
        F(fn_montrer, RVA_MONTRER)(arc, arcs[i].place, F(fn_police, RVA_POLICE)(LIRE(uint32_t, p + 0x9C)), 0, v,
                                   arcs[i].angle * 57.2957764f + 90);
        __atomic_or_fetch(&demandes, 1u << i, __ATOMIC_RELAXED);
    }
    __atomic_store_n(&occupe, 0, __ATOMIC_RELEASE);
}

static int chiffre(char c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

static void vider(void) {
    for (int i = 0; i < MAX; i++) __atomic_store_n(&peds[i], 0, __ATOMIC_RELEASE);
    n_suivis = 0;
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

static void tick(uintptr_t user, uint32_t frame, double dt, bool joueur_pret) {
    (void)user; (void)frame;
    age += dt;
    attente += dt;
    battement += dt;
    if (branche) {
        lire();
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
}

static bool est(uint32_t rva, const uint8_t *code, size_t n) {
    uint8_t l[32];
    return n <= sizeof l && hote->memory.read(hote->title_base + rva, l, n) && !memcmp(l, code, n);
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
    if (!h->events.emit(h->events.ctx, PENGVIN_UTF8_LIT("vise:register_scripts"),
                        (pengvin_utf8_t){(const uint8_t *)json, (size_t)n}, 0)) {
        LOG(h, PENGVIN_LOG_ERROR, "VISE n'a pas pu être prévenu : scripts non chargés");
        return false;
    }
    cb->tick = tick;
    cb->shutdown = arret;
    LOG(h, PENGVIN_LOG_INFO, "scripts confiés à VISE");
    return true;
}

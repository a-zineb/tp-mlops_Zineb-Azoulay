// Essai de la couche service sans ecran : node essai.mjs
import { API } from './src/config.js';
import { predire } from './src/service.js';

const benali = { montant: 1800, anciennete: 30, freq_24h: 4, nuit: 1 };

async function essayer(cas, api, transaction, delaiMs) {
  const debut = Date.now();
  try {
    const p = await predire(api, transaction, delaiMs);
    console.log(`${cas} -> fraude=${p.fraude} probabilite=${p.probabilite} ` +
      `version=${p.version_modele} ref=${p.id_requete}`);
  } catch (e) {
    console.log(`${cas} -> message affiche : "${e.message}"`);
  }
  console.log(`      (${Date.now() - debut} ms)`);
}

await essayer('1. dossier Benali  ', API, benali);
await essayer('2. montant = -5    ', API, { ...benali, montant: -5 });
await essayer('3. mauvaise cle    ', { ...API, cle: 'cle-perdue' }, benali);
await essayer('4. API arretee     ', { ...API, url: 'http://localhost:8999' }, benali);
await essayer('5. API muette (3 s)', { ...API, url: 'http://localhost:8998' }, benali, 3000);

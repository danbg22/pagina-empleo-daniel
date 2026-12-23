import json,re,sys,time,urllib.request
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,".")
from backend.providers import portales as p, corporate as c
UA={"User-Agent":"Camello/1.0 (consulta privada de empleo)","Accept":"application/json"}
def get(u):
    with urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=15) as r: return json.loads(r.read(20_000_000))
names=set()
try:
    d=json.load(urllib.request.urlopen("http://127.0.0.1:8090/api/jobs?q=&city=&page=1",timeout=60))
    for j in d["jobs"]:
        if j["source"] in ("Himalayas","Jobicy"): names.add(j["company"])
except Exception as e: print(e)
extra="""Mercado Libre;MercadoLibre;Globant;EPAM;PedidosYa;DiDi;Uber;Nubank;Platzi;Habi;La Haus;Bold;Tpaga;Frubana;Merqueo;Truora;Chiper;Treinta;Ontop;Deel;Remote;Oyster;Toptal;Kushki;Kavak;Rappi;RappiPay;Mono;Finaktiva;Addi;Tul;Laika;Quipux;PSL;Perficient;Endava;Thoughtworks;Globallogic;Encora;BairesDev;Jobsity;Gorilla Logic;Making Sense;Softtek;Modus Create;Andela;Turing;Crossover;Canonical;GitLab;Automattic;Zapier;Stripe;Shopify;Coinbase;Bitso;Ripio;Mural;Auth0;Okta;Salesforce;Oracle;Visa;Mastercard;Equifax;TransUnion;Siemens;ABB;Schneider Electric;Honeywell;Emerson;Rockwell;Baker Hughes;Halliburton;SLB;Weatherford;Ecopetrol;Terpel;Bavaria;ABInBev;Diageo;Heineken;Nestle;Unilever;PepsiCo;Mondelez;Kimberly Clark;Colgate;Loreal;Natura;Belcorp;Yanbal;Falabella;Sodimac;Homecenter;Alkosto;Exito;Jeronimo Martins;Ara;D1;Decathlon;IKEA;Zara;Inditex;H&M;Adidas;Nike;Puma;Skechers;Marriott;Hilton;Hyatt;Accor;Decameron;Avianca;LATAM Airlines;Wingo;Copa;Maersk;DHL;FedEx;UPS;Kuehne Nagel;DSV;CEVA Logistics;Hapag Lloyd;Amazon;Google;Microsoft;IBM;Kyndryl;Accenture;Deloitte;KPMG;EY;PwC;BDO;Grant Thornton;Bain;McKinsey;BCG;Concentrix;Foundever;Sitel;TaskUs;Telus International;TTEC;Atento;Konecta;Solvo;Solvo Global;Hire Horatio;Horatio;SupportYourApp;Conduent;Alorica;Webhelp;Majorel;Transperfect;Lionbridge;Appen;Outlier;Scale AI;Remotasks;Vention;Sofka;Pragma;Ceiba Software;Yuxi Global;Koombea;Rokk3r;Condor Labs;Talos Digital;Zemoga;Globalwork;Lulo Bank;Nequi;Movii;Ualá;Uala;Mercado Pago;PayU;PayPal;Wompi;Evertec;dLocal;EBANX;Belvo;Prometeo;Yuno;Simetrik;Clara;Jeeves;Tribal;Xepelin;R2;Cobre;Minka;Bancolombia;Davivienda;Scotiabank;BBVA;Itau;Citi;JP Morgan;Blackrock;Sura;Mapfre;Allianz;Zurich;AXA;Chubb;Liberty;MetLife;Colmedica;Keralty;Novartis;Roche;Pfizer;Sanofi;Bayer;GSK;AstraZeneca;Merck;MSD;Abbott;Medtronic;Boston Scientific;Stryker;Baxter;Fresenius;Straumann;IQVIA;Parexel;ICON;Syneos;Fortrea;Ferrero;Mars;Cargill;Bunge;Corteva;Yara;Holcim;Cemex;Argos;Saint Gobain;Sika;Knauf;Otis;Schindler;Kone;TK Elevator;Enel;Celsia;EPM;Isagen;AES;Statkraft;Solarpack;Atlas Renewable;Enerfin;Erco Energia;Erco;Bia Energy;Solenium;Unergy;Newmont;AngloGold Ashanti;Drummond;Glencore;Aris Mining;Mineros;Tetra Tech;WSP;Arup;Jacobs;Worley;Wood;Hatch;SNC Lavalin;AtkinsRealis;ERM;Ramboll;Arcadis;Mott MacDonald;Save the Children;NRC;Mercy Corps;IRC;Chemonics;Tetra Pak;Ball;Crown;Smurfit;Smurfit Kappa;Avery Dennison;3M;Dow;BASF;Croda;Ecolab;Diversey;Sodexo;Compass Group;ISS;CBRE;JLL;Cushman;Colliers;WeWork;Spaces;Regus;Crehana;Duolingo;Coursera;Open English;Preply;Cambly;Berlitz;Torre;Workana;Factorial;Buk;Pandape;Talently;Revelo;Near;Athyna;Howdy;HireLATAM;Scale Army;Somewhere;Pearl Talent;Virtual Latinos;Wing Assistant;Magic;Belay;Boldly;NeoWork;Ideaware;Berry Virtual;20four7VA;BruntWork;Hire With Near;Sagan;CloudTalk;Zendesk;Intercom;Twilio;Lemon.io;X-Team;Arc;Clipboard Health;Tether;Kraken;Bitfinex;Chainlink;Consensys;Parity;Nethermind;OpenZeppelin;Smartling;Welocalize;RWS;Veeam;Rackspace;Cognizant;Infosys;TCS;Wipro;HCL;Capgemini;NTT Data;Stefanini;Indra;Minsait;Everis;Sonda;GFT;Avanade;Slalom;Hexaware;Unosquare;Ciklum;Luxoft;N-iX;Sigma;Distillery;Parser;Nearsure;Lean Tech;Blankfactor;Growth Acceleration Partners;Tiger Analytics;Factored;Rockstar Coders;Loka;Caylent;Monks;MediaMonks;Dept;WPP;Publicis;VML;Ogilvy;Havas;Dentsu;Huge;R/GA;Work & Co;AKQA;Netflix;Spotify;TikTok;Meta;Airbnb;Booking;Despegar;Expedia;Hostaway;Sonder;Selina;Kasa;Vacasa;Hopper;Trafilea;Theorem;Lingokids;PlayStation;Teravision Games;Epic Games;Playrix;Gameloft;Ubisoft;Unity;AECOM;Bosch;SGS;Bureau Veritas;Intertek;TUV;Applus;DNV;Cotecna;Continental;Michelin;Goodyear;Renault;GM;Hino;Toyota;Volvo;Scania;Auteco;Yamaha;Mondi;Cloudflare;MongoDB;Elastic;Databricks;Snowflake;Confluent;HashiCorp;Grafana Labs;Datadog;New Relic;Dynatrace;Sophos;Fortinet;Palo Alto Networks;CrowdStrike;SentinelOne;Zscaler;Netskope;Lumu;Lumu Technologies;Fluid Attacks;Appgate;Tenable;Ripple;Yalo;Botmaker;Treble;Leadsales;Vtex;Siigo;Alegra;Loggro;World Office;Heinsohn;Psicologia y Mente;Terapify;Sanvello;Mejor;Sesame;SURA;Coderhouse;Holberton;Henry;Correlation One;Make It Real;Ubits;Slang;Bodytech;Smart Fit;Fitpal;Leal;Savvy;Mensajeros Urbanos;Liftit;Muncher;Foodology;RobinFood;Crepes;McDonalds;Arcos Dorados;Starbucks;Alsea;Burger King;Dominos;Papa Johns;Juan Valdez;Procafecol""".split(";")
names|=set(extra)
def slugs(n):
    n=n.lower().replace("&","and"); a=re.sub(r"[^a-z0-9]+","",n); b=re.sub(r"[^a-z0-9]+","-",n).strip("-")
    core=re.sub(r"\b(inc|llc|ltd|corp|corporation|group|global|technologies|technology|labs|solutions|software|company|co|sas|sa)\b","",n); d=re.sub(r"[^a-z0-9]+","",core)
    return {x for x in (a,b,d) if len(x)>2}
S=sorted({s for n in names for s in slugs(n)})
hits={"gh":{}, "lever":{}, "ashby":{}, "sr":{}, "workable":{}, "recruitee":{}}
def gh(s):
    if s in p._GREENHOUSE: return
    try: d=get(f"https://boards-api.greenhouse.io/v1/boards/{s}/jobs")
    except Exception: return
    n=[j["title"] for j in d.get("jobs",[]) if p._greenhouse_city(((j.get("location") or {}).get("name")) or "")]
    if n: hits["gh"][s]=[len(n),len(d["jobs"]),n[:3], get(f"https://boards-api.greenhouse.io/v1/boards/{s}").get("name")]
def lv(s):
    if s in p._LEVER: return
    try: d=get(f"https://api.lever.co/v0/postings/{s}?mode=json")
    except Exception: return
    n=[j["text"] for j in d if (j.get("country") or "").upper()=="CO"]
    if n: hits["lever"][s]=[len(n),len(d),n[:3]]
def ash(s):
    if s in c.ASHBY.values(): return
    try: d=get(f"https://api.ashbyhq.com/posting-api/job-board/{s}")
    except Exception: return
    n=[j["title"] for j in d.get("jobs",[]) if any((((q.get("address") or {}).get("postalAddress") or {}).get("addressCountry") or "").lower() in ("colombia","co") for q in [j,*(j.get("secondaryLocations") or [])])]
    if n: hits["ashby"][s]=[len(n),len(d["jobs"]),n[:3]]
def wk(s):
    try: d=get(f"https://apply.workable.com/api/v1/widget/accounts/{s}")
    except Exception: return
    n=[j["title"] for j in d.get("jobs",[]) if (j.get("country") or "").lower()=="colombia"]
    if n: hits["workable"][s]=[len(n),len(d["jobs"]),n[:3],d.get("name")]
def rec(s):
    try: d=get(f"https://{s}.recruitee.com/api/offers/")
    except Exception: return
    n=[j["title"] for j in d.get("offers",[]) if (j.get("country_code") or "").upper()=="CO"]
    if n: hits["recruitee"][s]=[len(n),len(d["offers"]),n[:3]]
def sr(n):
    for s in {re.sub(r"[^A-Za-z0-9]+","",n), re.sub(r"[^A-Za-z0-9]+","",n.title())}:
        if s in p._SMART or len(s)<2: continue
        try: d=get(f"https://api.smartrecruiters.com/v1/companies/{s}/postings?country=co&limit=5&destination=PUBLIC")
        except Exception: continue
        if d.get("totalFound"): hits["sr"][d["content"][0]["company"]["identifier"]]=[d["totalFound"],[x["name"] for x in d["content"][:3]],d["content"][0]["company"]["name"]]
t=time.time()
with ThreadPoolExecutor(12) as ex:
    for f,l in ((gh,S),(lv,S),(ash,S),(sr,sorted(names))): list(ex.map(f,l))
with ThreadPoolExecutor(3) as ex:
    for f,l in ((rec,S),): list(ex.map(f,l))
json.dump({"n":len(names),"s":len(S),"t":time.time()-t,**hits},open("build/web/_p.json","w"),ensure_ascii=False)
print("LISTO",{k:len(v) for k,v in hits.items()},time.time()-t)

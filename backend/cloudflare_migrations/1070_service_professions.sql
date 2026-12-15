-- Brazilian Ministry of Labor CBO 2002 occupation catalog.
-- Source CSVs (official downloads):
-- https://www.gov.br/trabalho-e-emprego/pt-br/assuntos/cbo/servicos/downloads/cbo2002-ocupacao.csv
-- https://www.gov.br/trabalho-e-emprego/pt-br/assuntos/cbo/servicos/downloads/cbo2002-familia.csv
-- https://www.gov.br/trabalho-e-emprego/pt-br/assuntos/cbo/servicos/downloads/cbo2002-sinonimo.csv
-- Curated service subset: CBO major groups 2, 3, 5, and 9; exclude research-only,
-- factory/industrial-only, public administration, and transport-specific families.

CREATE TABLE IF NOT EXISTS "ServiceProfession" (
  "cboCode" TEXT NOT NULL PRIMARY KEY,
  "title" TEXT NOT NULL,
  "familyCode" TEXT NOT NULL,
  "familyName" TEXT NOT NULL,
  "searchText" TEXT NOT NULL,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0,1))
);

CREATE INDEX IF NOT EXISTS "ServiceProfession_active_family_title_idx"
  ON "ServiceProfession"("active","familyName","title");

CREATE TABLE IF NOT EXISTS "StoreProfession" (
  "storeId" TEXT NOT NULL REFERENCES "Store"("id") ON DELETE CASCADE,
  "cboCode" TEXT NOT NULL REFERENCES "ServiceProfession"("cboCode") ON DELETE RESTRICT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("storeId","cboCode")
);

CREATE INDEX IF NOT EXISTS "StoreProfession_code_store_idx"
  ON "StoreProfession"("cboCode","storeId");

ALTER TABLE "StoreLinkRequest" ADD COLUMN "professionCodesJson" TEXT NOT NULL DEFAULT '[]';
ALTER TABLE "StoreServiceRequest" ADD COLUMN "professionCode" TEXT REFERENCES "ServiceProfession"("cboCode") ON DELETE SET NULL;
ALTER TABLE "StoreServiceRequest" ADD COLUMN "serviceCity" TEXT;
ALTER TABLE "StoreServiceRequest" ADD COLUMN "serviceNeighborhood" TEXT;
ALTER TABLE "StoreServiceRequestOffer" ADD COLUMN "quotedAmountCents" INTEGER CHECK ("quotedAmountCents" IS NULL OR ("quotedAmountCents">=0 AND "quotedAmountCents"<=100000000));
ALTER TABLE "StoreServiceRequestOffer" ADD COLUMN "providerMessage" TEXT;
ALTER TABLE "StoreServiceRequestOffer" ADD COLUMN "updatedAt" TEXT;

CREATE TABLE IF NOT EXISTS "StoreServiceRequestMessage" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL,
  "storeId" TEXT NOT NULL,
  "senderUserId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "message" TEXT NOT NULL CHECK (length(trim("message")) BETWEEN 1 AND 2000),
  "createdAt" TEXT NOT NULL,
  FOREIGN KEY ("requestId","storeId")
    REFERENCES "StoreServiceRequestOffer"("requestId","storeId") ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS "StoreServiceRequestMessage_thread_created_idx"
  ON "StoreServiceRequestMessage"("requestId","storeId","createdAt");
CREATE INDEX IF NOT EXISTS "StoreServiceRequest_profession_status_idx"
  ON "StoreServiceRequest"("professionCode","status","createdAt");

INSERT OR IGNORE INTO "StoreBusinessTemplate"
  ("id","name","capabilitiesJson","questionsJson","sortOrder")
VALUES
  ('profession_service','Atendimento profissional','["appointments","quotes","at_home","emergency"]',
   '[{"key":"attendance_modes","label":"Onde você atende?","type":"multi_choice","required":true,"options":[{"value":"at_customer","label":"No endereço do cliente"},{"value":"at_store","label":"No meu local de atendimento"}]},{"key":"service_radius_km","label":"Até quantos quilômetros você atende?","type":"number","required":true,"capability":"at_home","min":1,"max":150},{"key":"emergency_available","label":"Aceita chamados urgentes?","type":"boolean","required":true,"capability":"emergency"}]',
   100);

INSERT OR IGNORE INTO "StoreBusinessCategory"
  ("id","name","groupName","searchTerms","templateId","sortOrder")
VALUES
  ('service_professional','Prestador de serviço','Profissionais','profissional autônomo serviço domiciliar local','profession_service',100);

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('201105','Bioengenheiro','2011','Profissionais da biotecnologia','bioengenheiro profissionais da biotecnologia'),
  ('201110','Biotecnologista','2011','Profissionais da biotecnologia','biotecnologista profissionais da biotecnologia'),
  ('201115','Geneticista','2011','Profissionais da biotecnologia','geneticista profissionais da biotecnologia'),
  ('201210','Especialista em calibrações metrológicas','2012','Profissionais da metrologia','especialista em calibracoes metrologicas profissionais da metrologia metrologista de calibracoes responsavel tecnico da calibracao metrologica'),
  ('201215','Especialista em ensaios metrológicos','2012','Profissionais da metrologia','especialista em ensaios metrologicos profissionais da metrologia inspetor de ensaios metrologicos metrologista de ensaios operador de ensaios na metrologia responsavel tecnico de ensaios metrologicos'),
  ('201220','Especialista em instrumentação metrológica','2012','Profissionais da metrologia','especialista em instrumentacao metrologica profissionais da metrologia'),
  ('201225','Especialista em materiais de referência metrológica','2012','Profissionais da metrologia','especialista em materiais de referencia metrologica profissionais da metrologia'),
  ('202105','Engenheiro mecatrônico','2021','Engenheiros de controle e automação, engenheiros mecatrônicos e afins','engenheiro mecatronico engenheiros de controle e automacao engenheiros mecatronicos e afins'),
  ('202110','Engenheiro de controle e automação','2021','Engenheiros de controle e automação, engenheiros mecatrônicos e afins','engenheiro de controle e automacao engenheiros de controle e automacao engenheiros mecatronicos e afins engenheiro de automacao engenheiro de controle engenheiro de instrumentacao'),
  ('202115','Tecnólogo em mecatrônica','2021','Engenheiros de controle e automação, engenheiros mecatrônicos e afins','tecnologo em mecatronica engenheiros de controle e automacao engenheiros mecatronicos e afins tecnologo em mecatronica industrial');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('204105','Perito criminal','2041','Peritos criminais e judiciais','perito criminal peritos criminais e judiciais perito criminal federal perito criminalistico perito criminalistico engenheiro perito criminalistico quimico perito oficial'),
  ('204110','Perito judicial','2041','Peritos criminais e judiciais','perito judicial peritos criminais e judiciais perito forense de formacao especifica perito judicial acidentologo de transito e transporte perito judicial audio e imagem perito judicial avaliador de bens moveis perito judicial contabil perito judicial de formacao especifica perito judicial de incendio automotivo e explosoes perito judicial de incendio de edificacoes perito judicial em engenharia perito judicial grafotecnico documentoscopico perito judicial tecnico industrial'),
  ('211105','Atuário','2111','Profissionais da matemática','atuario profissionais da matematica'),
  ('211110','Especialista em pesquisa operacional','2111','Profissionais da matemática','especialista em pesquisa operacional profissionais da matematica analista de pesquisa operacional'),
  ('211115','Matemático','2111','Profissionais da matemática','matematico profissionais da matematica'),
  ('211120','Matemático aplicado','2111','Profissionais da matemática','matematico aplicado profissionais da matematica matematico computacional matematico industrial'),
  ('211205','Estatístico','2112','Profissionais de estatística e afins','estatistico profissionais de estatistica e afins amostrista estatistico analista'),
  ('211210','Estatístico (estatística aplicada)','2112','Profissionais de estatística e afins','estatistico estatistica aplicada profissionais de estatistica e afins bioestatistico demografo econometrista'),
  ('211215','Estatístico teórico','2112','Profissionais de estatística e afins','estatistico teorico profissionais de estatistica e afins'),
  ('211220','Cientista de dados','2112','Profissionais de estatística e afins','cientista de dados profissionais de estatistica e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('212205','Engenheiro de aplicativos em computação','2122','Engenheiros em computação','engenheiro de aplicativos em computacao engenheiros em computacao engenheiro de sistemas computacionais aplicativos engenheiro de softwares computacionais'),
  ('212210','Engenheiro de equipamentos em computação','2122','Engenheiros em computação','engenheiro de equipamentos em computacao engenheiros em computacao engenheiro de hardware computacional engenheiro de sistemas computacionais equipamentos'),
  ('212215','Engenheiros de sistemas operacionais em computação','2122','Engenheiros em computação','engenheiros de sistemas operacionais em computacao engenheiros em computacao engenheiro de software computacional basico engenheiro de suporte de sistemas operacionais em computacao'),
  ('212305','Administrador de banco de dados','2123','Administradores de tecnologia da informação','administrador de banco de dados administradores de tecnologia da informacao dba tecnologo em banco de dados'),
  ('212310','Administrador de redes','2123','Administradores de tecnologia da informação','administrador de redes administradores de tecnologia da informacao administrador de rede e de sistemas computacionais administrador de sistema operacional de rede tecnologo em redes de computadores'),
  ('212315','Administrador de sistemas operacionais','2123','Administradores de tecnologia da informação','administrador de sistemas operacionais administradores de tecnologia da informacao administrador de sistemas computacionais administrador de sistemas operacionais de rede analista de aplicativo basico software'),
  ('212320','Administrador em segurança da informação','2123','Administradores de tecnologia da informação','administrador em seguranca da informacao administradores de tecnologia da informacao analista em seguranca da informacao especialista em seguranca da informacao tecnologo em seguranca da informacao'),
  ('212405','Analista de desenvolvimento de sistemas','2124','Analistas de tecnologia da informação','analista de desenvolvimento de sistemas analistas de tecnologia da informacao analista de desenvolvimento de software analista de sistemas analista de sistemas web consultor de sistemas de ti consultor de tecnologia da informacao desenvolvedor de ti especialista de sistemas de ti tecnologo em analise de desenvolvimento de sistema tecnologo em processamento de dados tecnologo em sistemas para internet'),
  ('212410','Analista de redes e de comunicação de dados','2124','Analistas de tecnologia da informação','analista de redes e de comunicacao de dados analistas de tecnologia da informacao analista de comunicacao teleprocessamento analista de infraestrutura analista de rede analista de telecomunicacao'),
  ('212415','Analista de sistemas de automação','2124','Analistas de tecnologia da informação','analista de sistemas de automacao analistas de tecnologia da informacao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('212420','Analista de suporte computacional','2124','Analistas de tecnologia da informação','analista de suporte computacional analistas de tecnologia da informacao analista de suporte analista de suporte de banco de dados analista de suporte de sistema analista de suporte tecnico'),
  ('212425','Arquiteto de soluções de tecnologia da informação','2124','Analistas de tecnologia da informação','arquiteto de solucoes de tecnologia da informacao analistas de tecnologia da informacao arquiteto de sistemas de ti'),
  ('212430','Analista de testes de tecnologia da informação','2124','Analistas de tecnologia da informação','analista de testes de tecnologia da informacao analistas de tecnologia da informacao analista de qualidade de ti analista de testes automatizados de ti'),
  ('213105','Físico','2131','Físicos','fisico fisicos'),
  ('213110','Físico (acústica)','2131','Físicos','fisico acustica fisicos'),
  ('213115','Físico (atômica e molecular)','2131','Físicos','fisico atomica e molecular fisicos'),
  ('213120','Físico (cosmologia)','2131','Físicos','fisico cosmologia fisicos cosmologo'),
  ('213125','Físico (estatística e matemática)','2131','Físicos','fisico estatistica e matematica fisicos'),
  ('213130','Físico (fluidos)','2131','Físicos','fisico fluidos fisicos'),
  ('213135','Físico (instrumentação)','2131','Físicos','fisico instrumentacao fisicos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('213140','Físico (matéria condensada)','2131','Físicos','fisico materia condensada fisicos fisico estado solido'),
  ('213145','Físico (materiais)','2131','Físicos','fisico materiais fisicos'),
  ('213150','Físico (medicina)','2131','Físicos','fisico medicina fisicos fisico hospitalar fisico medico'),
  ('213155','Físico (nuclear e reatores)','2131','Físicos','fisico nuclear e reatores fisicos fisico nuclear'),
  ('213160','Físico (óptica)','2131','Físicos','fisico optica fisicos'),
  ('213165','Físico (partículas e campos)','2131','Físicos','fisico particulas e campos fisicos'),
  ('213170','Físico (plasma)','2131','Físicos','fisico plasma fisicos'),
  ('213175','Físico (térmica)','2131','Físicos','fisico termica fisicos'),
  ('213205','Químico','2132','Químicos','quimico quimicos quimico agricola quimico ambiental quimico analista quimico bromatologista quimico consultor quimico de alimentos quimico de controle de qualidade quimico de embalagens quimico de laboratorio quimico de laboratorio de controle quimico de laboratorios de solos quimico fisico quimica quimico quimica inorganica quimico quimica nuclear quimico quimica organica quimico tratamento de agua'),
  ('213215','Tecnólogo em processos químicos','2132','Químicos','tecnologo em processos quimicos quimicos tecnologo em processos quimicos industriais');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('213305','Astrônomo','2133','Profissionais das ciências atmosféricas e espaciais e de astronomia','astronomo profissionais das ciencias atmosfericas e espaciais e de astronomia'),
  ('213310','Geofísico espacial','2133','Profissionais das ciências atmosféricas e espaciais e de astronomia','geofisico espacial profissionais das ciencias atmosfericas e espaciais e de astronomia'),
  ('213315','Meteorologista','2133','Profissionais das ciências atmosféricas e espaciais e de astronomia','meteorologista profissionais das ciencias atmosfericas e espaciais e de astronomia'),
  ('213405','Geólogo','2134','Geólogos, oceanógrafos, geofísicos e afins','geologo geologos oceanografos geofisicos e afins'),
  ('213410','Geólogo de engenharia','2134','Geólogos, oceanógrafos, geofísicos e afins','geologo de engenharia geologos oceanografos geofisicos e afins'),
  ('213415','Geofísico','2134','Geólogos, oceanógrafos, geofísicos e afins','geofisico geologos oceanografos geofisicos e afins'),
  ('213420','Geoquímico','2134','Geólogos, oceanógrafos, geofísicos e afins','geoquimico geologos oceanografos geofisicos e afins'),
  ('213425','Hidrogeólogo','2134','Geólogos, oceanógrafos, geofísicos e afins','hidrogeologo geologos oceanografos geofisicos e afins'),
  ('213430','Paleontólogo','2134','Geólogos, oceanógrafos, geofísicos e afins','paleontologo geologos oceanografos geofisicos e afins'),
  ('213435','Petrógrafo','2134','Geólogos, oceanógrafos, geofísicos e afins','petrografo geologos oceanografos geofisicos e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('213440','Oceanógrafo','2134','Geólogos, oceanógrafos, geofísicos e afins','oceanografo geologos oceanografos geofisicos e afins oceanologo'),
  ('214005','Engenheiro ambiental','2140','Engenheiros ambientais e afins','engenheiro ambiental engenheiros ambientais e afins engenheiro de meio ambiente'),
  ('214010','Tecnólogo em meio ambiente','2140','Engenheiros ambientais e afins','tecnologo em meio ambiente engenheiros ambientais e afins tecnologo em gestao ambiental tecnologo em processos ambientais tecnologo em saneamento ambiental'),
  ('214105','Arquiteto de edificações','2141','Arquitetos e urbanistas','arquiteto de edificacoes arquitetos e urbanistas engenheiro arquiteto projetista arquiteto'),
  ('214110','Arquiteto de interiores','2141','Arquitetos e urbanistas','arquiteto de interiores arquitetos e urbanistas'),
  ('214115','Arquiteto de patrimônio','2141','Arquitetos e urbanistas','arquiteto de patrimonio arquitetos e urbanistas arquiteto de restauro arquiteto restaurador conservador de edificacoes restaurador de edificacoes'),
  ('214120','Arquiteto paisagista','2141','Arquitetos e urbanistas','arquiteto paisagista arquitetos e urbanistas arquiteto da paisagem paisagista'),
  ('214125','Arquiteto urbanista','2141','Arquitetos e urbanistas','arquiteto urbanista arquitetos e urbanistas planejador urbano'),
  ('214130','Urbanista','2141','Arquitetos e urbanistas','urbanista arquitetos e urbanistas'),
  ('214205','Engenheiro civil','2142','Engenheiros civis e afins','engenheiro civil engenheiros civis e afins engenheiro de planejamento engenheiro orcamentista engenheiro projetista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214210','Engenheiro civil (aeroportos)','2142','Engenheiros civis e afins','engenheiro civil aeroportos engenheiros civis e afins'),
  ('214215','Engenheiro civil (edificações)','2142','Engenheiros civis e afins','engenheiro civil edificacoes engenheiros civis e afins'),
  ('214220','Engenheiro civil (estruturas metálicas)','2142','Engenheiros civis e afins','engenheiro civil estruturas metalicas engenheiros civis e afins'),
  ('214225','Engenheiro civil (ferrovias e metrovias)','2142','Engenheiros civis e afins','engenheiro civil ferrovias e metrovias engenheiros civis e afins'),
  ('214230','Engenheiro civil (geotécnia)','2142','Engenheiros civis e afins','engenheiro civil geotecnia engenheiros civis e afins engenheiro civil fundacoes engenheiro civil mecanica de solos'),
  ('214235','Engenheiro civil (hidrologia)','2142','Engenheiros civis e afins','engenheiro civil hidrologia engenheiros civis e afins'),
  ('214240','Engenheiro civil (hidráulica)','2142','Engenheiros civis e afins','engenheiro civil hidraulica engenheiros civis e afins'),
  ('214245','Engenheiro civil (pontes e viadutos)','2142','Engenheiros civis e afins','engenheiro civil pontes e viadutos engenheiros civis e afins'),
  ('214250','Engenheiro civil (portos e vias navegáveis)','2142','Engenheiros civis e afins','engenheiro civil portos e vias navegaveis engenheiros civis e afins'),
  ('214255','Engenheiro civil (rodovias)','2142','Engenheiros civis e afins','engenheiro civil rodovias engenheiros civis e afins engenheiro civil terraplanagem engenheiro de estradas engenheiro de geometria engenheiro de pavimentacao engenheiro de projetos viarios engenheiro de seguranca viaria engenheiro de sinalizacao viaria engenheiro rodoviario');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214260','Engenheiro civil (saneamento)','2142','Engenheiros civis e afins','engenheiro civil saneamento engenheiros civis e afins engenheiro civil obras sanitarias engenheiro sanitarista'),
  ('214265','Engenheiro civil (túneis)','2142','Engenheiros civis e afins','engenheiro civil tuneis engenheiros civis e afins'),
  ('214270','Engenheiro civil (transportes e trânsito)','2142','Engenheiros civis e afins','engenheiro civil transportes e transito engenheiros civis e afins analista de projetos viarios analista de trafego analista de transportes e transito engenheiro de logistica engenheiro de operacao transporte rodoviario engenheiro de trafego engenheiro de transito engenheiro de transportes'),
  ('214280','Tecnólogo em construção civil','2142','Engenheiros civis e afins','tecnologo em construcao civil engenheiros civis e afins tecnologo em construcao civil modalidade edificios tecnologo em construcao civil modalidade hidraulica tecnologo em construcao civil modalidade movimento de terra e pavimentacao tecnologo em construcao de edificios tecnologo em controle de obras tecnologo em edificacoes tecnologo em estradas'),
  ('214305','Engenheiro eletricista','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletricista engenheiros eletricistas eletronicos e afins engenheiro eletrico engenheiro eletrotecnico'),
  ('214310','Engenheiro eletrônico','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletronico engenheiros eletricistas eletronicos e afins'),
  ('214315','Engenheiro eletricista de manutenção','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletricista de manutencao engenheiros eletricistas eletronicos e afins engenheiro de manutencao eletrica'),
  ('214320','Engenheiro eletricista de projetos','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletricista de projetos engenheiros eletricistas eletronicos e afins engenheiro de projetos eletricos engenheiro eletrotecnico de projetos'),
  ('214325','Engenheiro eletrônico de manutenção','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletronico de manutencao engenheiros eletricistas eletronicos e afins engenheiro de manutencao eletronica'),
  ('214330','Engenheiro eletrônico de projetos','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro eletronico de projetos engenheiros eletricistas eletronicos e afins engenheiro de projetos eletronicos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214335','Engenheiro de manutenção de telecomunicações','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro de manutencao de telecomunicacoes engenheiros eletricistas eletronicos e afins'),
  ('214340','Engenheiro de telecomunicações','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro de telecomunicacoes engenheiros eletricistas eletronicos e afins engenheiro de comutacao engenheiro de trafego telefonico engenheiro de transmissao'),
  ('214345','Engenheiro projetista de telecomunicações','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro projetista de telecomunicacoes engenheiros eletricistas eletronicos e afins engenheiro de projetos de telecomunicacoes engenheiro de projetos de telefonia'),
  ('214350','Engenheiro de redes de comunicação','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro de redes de comunicacao engenheiros eletricistas eletronicos e afins engenheiro de sistemas de comunicacao'),
  ('214360','Tecnólogo em eletricidade','2143','Engenheiros eletricistas, eletrônicos e afins','tecnologo em eletricidade engenheiros eletricistas eletronicos e afins engenheiro operacional em eletrotecnica'),
  ('214365','Tecnólogo em eletrônica','2143','Engenheiros eletricistas, eletrônicos e afins','tecnologo em eletronica engenheiros eletricistas eletronicos e afins'),
  ('214370','Tecnólogo em telecomunicações','2143','Engenheiros eletricistas, eletrônicos e afins','tecnologo em telecomunicacoes engenheiros eletricistas eletronicos e afins especialista em telecomunicacoes tecnologo tecnologo em redes de telecomunicacoes tecnologo em sistemas de telecomunicacoes tecnologo em telematica'),
  ('214375','Engenheiro de energia','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro de energia engenheiros eletricistas eletronicos e afins'),
  ('214380','Engenheiro biomédico','2143','Engenheiros eletricistas, eletrônicos e afins','engenheiro biomedico engenheiros eletricistas eletronicos e afins engenheiro clinico'),
  ('214405','Engenheiro mecânico','2144','Engenheiros mecânicos e afins','engenheiro mecanico engenheiros mecanicos e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214410','Engenheiro mecânico automotivo','2144','Engenheiros mecânicos e afins','engenheiro mecanico automotivo engenheiros mecanicos e afins engenheiro de manutencao de veiculos engenheiro mecanico automobilistico engenheiro mecanico veiculos automotores'),
  ('214415','Engenheiro mecânico (energia nuclear)','2144','Engenheiros mecânicos e afins','engenheiro mecanico energia nuclear engenheiros mecanicos e afins engenheiro mecanico nuclear'),
  ('214425','Engenheiro aeronáutico','2144','Engenheiros mecânicos e afins','engenheiro aeronautico engenheiros mecanicos e afins'),
  ('214505','Engenheiro químico','2145','Engenheiros químicos e afins','engenheiro quimico engenheiros quimicos e afins engenheiro de desenvolvimento quimico engenheiro de processamento quimico engenheiro quimico alimentos e bebidas engenheiro quimico controle de qualidade engenheiro quimico de processos engenheiro quimico de producao engenheiro quimico de projetos engenheiro quimico em geral'),
  ('214510','Engenheiro químico (indústria química)','2145','Engenheiros químicos e afins','engenheiro quimico industria quimica engenheiros quimicos e afins engenheiro de industria quimica engenheiro quimico acidos e bases engenheiro quimico acucar e alcool engenheiro quimico cosmeticos higiene e limpeza engenheiro quimico fertilizantes engenheiro quimico produtos farmaceuticos engenheiro quimico solventes e tintas'),
  ('214520','Engenheiro químico (papel e celulose)','2145','Engenheiros químicos e afins','engenheiro quimico papel e celulose engenheiros quimicos e afins engenheiro de celulose e papel engenheiro quimico celulose engenheiro quimico papel'),
  ('214525','Engenheiro químico (petróleo e borracha)','2145','Engenheiros químicos e afins','engenheiro quimico petroleo e borracha engenheiros quimicos e afins engenheiro quimico borracha engenheiro quimico derivados de petroleo engenheiro quimico petroleo e petroquimica engenheiro quimico plastico'),
  ('214530','Engenheiro químico (utilidades e meio ambiente)','2145','Engenheiros químicos e afins','engenheiro quimico utilidades e meio ambiente engenheiros quimicos e afins engenheiro quimico meio ambiente engenheiro quimico utilidades'),
  ('214535','Tecnólogo em produção sulcroalcooleira','2145','Engenheiros químicos e afins','tecnologo em producao sulcroalcooleira engenheiros quimicos e afins tecnologo em producao de acucar e alcool'),
  ('214540','Engenheiro têxtil','2145','Engenheiros químicos e afins','engenheiro textil engenheiros quimicos e afins engenheiro quimico textil');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214605','Engenheiro de materiais','2146','Engenheiros metalurgistas, de materiais e afins','engenheiro de materiais engenheiros metalurgistas de materiais e afins engenheiro de materiais ceramica engenheiro de materiais metais engenheiro de materiais polimeros'),
  ('214610','Engenheiro metalurgista','2146','Engenheiros metalurgistas, de materiais e afins','engenheiro metalurgista engenheiros metalurgistas de materiais e afins engenheiro metalurgico engenheiro metalurgico producao de metais engenheiro metalurgico siderurgia engenheiro metalurgico tratamento de metais'),
  ('214615','Tecnólogo em metalurgia','2146','Engenheiros metalurgistas, de materiais e afins','tecnologo em metalurgia engenheiros metalurgistas de materiais e afins tecnologo em processos metalurgicos tecnologo metalurgista'),
  ('214705','Engenheiro de minas','2147','Engenheiros de minas e afins','engenheiro de minas engenheiros de minas e afins consultor tecnico na extracao mineral engenheiro de beneficiamento de minerio engenheiro de concentracao engenheiro de minas carvao engenheiro de mineracao engenheiro de tratamento de minerio engenheiro tuneleiro prospector de jazidas prospector de minerais prospector de minerios'),
  ('214710','Engenheiro de minas (beneficiamento)','2147','Engenheiros de minas e afins','engenheiro de minas beneficiamento engenheiros de minas e afins'),
  ('214715','Engenheiro de minas (lavra a céu aberto)','2147','Engenheiros de minas e afins','engenheiro de minas lavra a ceu aberto engenheiros de minas e afins'),
  ('214720','Engenheiro de minas (lavra subterrânea)','2147','Engenheiros de minas e afins','engenheiro de minas lavra subterranea engenheiros de minas e afins'),
  ('214725','Engenheiro de minas (pesquisa mineral)','2147','Engenheiros de minas e afins','engenheiro de minas pesquisa mineral engenheiros de minas e afins'),
  ('214730','Engenheiro de minas (planejamento)','2147','Engenheiros de minas e afins','engenheiro de minas planejamento engenheiros de minas e afins'),
  ('214735','Engenheiro de minas (processo)','2147','Engenheiros de minas e afins','engenheiro de minas processo engenheiros de minas e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214740','Engenheiro de minas (projeto)','2147','Engenheiros de minas e afins','engenheiro de minas projeto engenheiros de minas e afins'),
  ('214745','Tecnólogo em petróleo e gás','2147','Engenheiros de minas e afins','tecnologo em petroleo e gas engenheiros de minas e afins'),
  ('214750','Tecnólogo em rochas ornamentais','2147','Engenheiros de minas e afins','tecnologo em rochas ornamentais engenheiros de minas e afins'),
  ('214805','Engenheiro agrimensor','2148','Engenheiros agrimensores e engenheiros cartógrafos','engenheiro agrimensor engenheiros agrimensores e engenheiros cartografos agrimensor'),
  ('214810','Engenheiro cartógrafo','2148','Engenheiros agrimensores e engenheiros cartógrafos','engenheiro cartografo engenheiros agrimensores e engenheiros cartografos cartografo engenheiro de geodesia e topografia'),
  ('214905','Engenheiro de produção','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de producao engenheiros de producao qualidade seguranca e afins engenheiro de organizacao e metodos engenheiro de organizacao industrial engenheiro de planejamento industrial engenheiro de processamento engenheiro de processos'),
  ('214910','Engenheiro de controle de qualidade','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de controle de qualidade engenheiros de producao qualidade seguranca e afins engenheiro de qualidade especialista em controle de qualidade e planejamento planejador de controle de qualidade'),
  ('214915','Engenheiro de segurança do trabalho','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de seguranca do trabalho engenheiros de producao qualidade seguranca e afins engenheiro de seguranca industrial'),
  ('214920','Engenheiro de riscos','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de riscos engenheiros de producao qualidade seguranca e afins'),
  ('214925','Engenheiro de tempos e movimentos','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de tempos e movimentos engenheiros de producao qualidade seguranca e afins engenheiro de analise de trabalho');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('214935','Tecnólogo em segurança do trabalho','2149','Engenheiros de produção, qualidade, segurança e afins','tecnologo em seguranca do trabalho engenheiros de producao qualidade seguranca e afins'),
  ('214940','Higienista ocupacional','2149','Engenheiros de produção, qualidade, segurança e afins','higienista ocupacional engenheiros de producao qualidade seguranca e afins higienista industrial'),
  ('214945','Engenheiro de logistica','2149','Engenheiros de produção, qualidade, segurança e afins','engenheiro de logistica engenheiros de producao qualidade seguranca e afins'),
  ('215105','Agente de manobra e docagem','2151','Oficiais de convés e afins','agente de manobra e docagem oficiais de conves e afins'),
  ('215110','Capitão de manobra da marinha mercante','2151','Oficiais de convés e afins','capitao de manobra da marinha mercante oficiais de conves e afins'),
  ('215115','Comandante da marinha mercante','2151','Oficiais de convés e afins','comandante da marinha mercante oficiais de conves e afins capitao de cabotagem comandante capitao de longo curso comandante primeiro oficial de nautica comandante segundo oficial de nautica comandante'),
  ('215120','Coordenador de operações de combate à poluição no meio aquaviário','2151','Oficiais de convés e afins','coordenador de operacoes de combate a poluicao no meio aquaviario oficiais de conves e afins'),
  ('215125','Imediato da marinha mercante','2151','Oficiais de convés e afins','imediato da marinha mercante oficiais de conves e afins capitao de cabotagem imediato capitao de longo curso imediato primeiro oficial de nautica imediato segundo oficial de nautica imediato'),
  ('215130','Inspetor de terminal','2151','Oficiais de convés e afins','inspetor de terminal oficiais de conves e afins'),
  ('215140','Oficial de quarto de navegação da marinha mercante','2151','Oficiais de convés e afins','oficial de quarto de navegacao da marinha mercante oficiais de conves e afins capitao de cabotagem capitao de longo curso primeiro oficial de nautica segundo oficial de nautica');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('215145','Prático de portos da marinha mercante','2151','Oficiais de convés e afins','pratico de portos da marinha mercante oficiais de conves e afins'),
  ('215205','Oficial superior de máquinas da marinha mercante','2152','Oficiais de máquinas da marinha mercante','oficial superior de maquinas da marinha mercante oficiais de maquinas da marinha mercante chefe de maquinas da marinha mercante'),
  ('215210','Primeiro oficial de máquinas da marinha mercante','2152','Oficiais de máquinas da marinha mercante','primeiro oficial de maquinas da marinha mercante oficiais de maquinas da marinha mercante sub chefe de maquinas da marinha mercante'),
  ('215215','Segundo oficial de máquinas da marinha mercante','2152','Oficiais de máquinas da marinha mercante','segundo oficial de maquinas da marinha mercante oficiais de maquinas da marinha mercante'),
  ('215220','Superintendente técnico no transporte aquaviário','2152','Oficiais de máquinas da marinha mercante','superintendente tecnico no transporte aquaviario oficiais de maquinas da marinha mercante inspetor de manutencao de maquinas aquaviarias'),
  ('221105','Biólogo','2211','Biólogos e afins','biologo biologos e afins analista de microbios biologista citologista hidrobiologista histologista insetologista microbiologista'),
  ('221205','Biomédico','2212','Biomédicos','biomedico biomedicos'),
  ('222105','Engenheiro agrícola','2221','Engenheiros agrossilvipecuários','engenheiro agricola engenheiros agrossilvipecuarios engenheiro de irrigacao e drenagem engenheiro especialista em construcoes rurais engenheiro especialista em construcoes rurais e ambiencia engenheiro especialista em mecanizacao agricola engenheiro especialista em secagem e armazenagem de graos tecnologo de engenharia rural'),
  ('222110','Engenheiro agrônomo','2221','Engenheiros agrossilvipecuários','engenheiro agronomo engenheiros agrossilvipecuarios agronomo engenheiro agronomo agricultura engenheiro agronomo solos engenheiro horticultor'),
  ('222115','Engenheiro de pesca','2221','Engenheiros agrossilvipecuários','engenheiro de pesca engenheiros agrossilvipecuarios consultor tecnico em aquicultura consultor tecnico em pesca engenheiro aquicultor engenheiro especialista em tecnologia de pesca engenheiro especialista em tecnologia de pescado');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('222120','Engenheiro florestal','2221','Engenheiros agrossilvipecuários','engenheiro florestal engenheiros agrossilvipecuarios consultor tecnico em exploracao vegetal engenheiro de fauna e flora engenheiro especialista em preservacao florestal engenheiro especialista em tecnologia de madeira engenheiro silvicultor reflorestador'),
  ('222125','Tecnólogo em agronegócio','2221','Engenheiros agrossilvipecuários','tecnologo em agronegocio engenheiros agrossilvipecuarios tecnologo em agronegocio digital'),
  ('222205','Engenheiro de alimentos','2222','Engenheiros de alimentos e afins','engenheiro de alimentos engenheiros de alimentos e afins'),
  ('222215','Tecnólogo em alimentos','2222','Engenheiros de alimentos e afins','tecnologo em alimentos engenheiros de alimentos e afins tecnologo em agroindustria tecnologo em laticinios tecnologo em processamento de carnes'),
  ('223204','Cirurgião dentista - auditor','2232','Cirurgiões-dentistas','cirurgiao dentista auditor cirurgioes dentistas'),
  ('223208','Cirurgião dentista - clínico geral','2232','Cirurgiões-dentistas','cirurgiao dentista clinico geral cirurgioes dentistas dentista odontologista odontologo'),
  ('223212','Cirurgião dentista - endodontista','2232','Cirurgiões-dentistas','cirurgiao dentista endodontista cirurgioes dentistas canalista endodontologo odontologo endodontista'),
  ('223216','Cirurgião dentista - epidemiologista','2232','Cirurgiões-dentistas','cirurgiao dentista epidemiologista cirurgioes dentistas'),
  ('223220','Cirurgião dentista - estomatologista','2232','Cirurgiões-dentistas','cirurgiao dentista estomatologista cirurgioes dentistas'),
  ('223224','Cirurgião dentista - implantodontista','2232','Cirurgiões-dentistas','cirurgiao dentista implantodontista cirurgioes dentistas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223228','Cirurgião dentista - odontogeriatra','2232','Cirurgiões-dentistas','cirurgiao dentista odontogeriatra cirurgioes dentistas dentista de idosos dentista de terceira idade'),
  ('223232','Cirurgião dentista - odontologista legal','2232','Cirurgiões-dentistas','cirurgiao dentista odontologista legal cirurgioes dentistas'),
  ('223236','Cirurgião dentista - odontopediatra','2232','Cirurgiões-dentistas','cirurgiao dentista odontopediatra cirurgioes dentistas dentista de crianca odontopediatra'),
  ('223240','Cirurgião dentista - ortopedista e ortodontista','2232','Cirurgiões-dentistas','cirurgiao dentista ortopedista e ortodontista cirurgioes dentistas dentista de aparelho ortodontista ortodontologo ortopedista maxilar'),
  ('223244','Cirurgião dentista - patologista bucal','2232','Cirurgiões-dentistas','cirurgiao dentista patologista bucal cirurgioes dentistas'),
  ('223248','Cirurgião dentista - periodontista','2232','Cirurgiões-dentistas','cirurgiao dentista periodontista cirurgioes dentistas dentista de gengivas periodontista'),
  ('223252','Cirurgião dentista - protesiólogo bucomaxilofacial','2232','Cirurgiões-dentistas','cirurgiao dentista protesiologo bucomaxilofacial cirurgioes dentistas protesista bucomaxilofacial'),
  ('223256','Cirurgião dentista - protesista','2232','Cirurgiões-dentistas','cirurgiao dentista protesista cirurgioes dentistas odontologo protesista protesista reabilitador oral'),
  ('223260','Cirurgião dentista - radiologista','2232','Cirurgiões-dentistas','cirurgiao dentista radiologista cirurgioes dentistas odontoradiologista'),
  ('223264','Cirurgião dentista - reabilitador oral','2232','Cirurgiões-dentistas','cirurgiao dentista reabilitador oral cirurgioes dentistas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223268','Cirurgião dentista - traumatologista bucomaxilofacial','2232','Cirurgiões-dentistas','cirurgiao dentista traumatologista bucomaxilofacial cirurgioes dentistas cirurgiao oral e maxilofacial odontologo cirurgia e traumatologia bucomaxilofacial'),
  ('223272','Cirurgião dentista de saúde coletiva','2232','Cirurgiões-dentistas','cirurgiao dentista de saude coletiva cirurgioes dentistas dentista de saude coletiva odontologista social odontologo de saude coletiva odontologo de saude publica'),
  ('223276','Cirurgião dentista - odontologia do trabalho','2232','Cirurgiões-dentistas','cirurgiao dentista odontologia do trabalho cirurgioes dentistas odontologia ocupacional'),
  ('223280','Cirurgião dentista - dentística','2232','Cirurgiões-dentistas','cirurgiao dentista dentistica cirurgioes dentistas dentistica restauradora'),
  ('223284','Cirurgião dentista - disfunção temporomandibular e dor orofacial','2232','Cirurgiões-dentistas','cirurgiao dentista disfuncao temporomandibular e dor orofacial cirurgioes dentistas dentista da dor disfuncao de atm disfuncao e dor dtm dof'),
  ('223288','Cirurgião dentista - odontologia para pacientes com necessidades especiais','2232','Cirurgiões-dentistas','cirurgiao dentista odontologia para pacientes com necessidades especiais cirurgioes dentistas dentista de cuidados especiais dentista de excepcionais dentista de pacientes com necessidades especiais dentista de pacientes especiais dentistas de deficientes'),
  ('223293','Cirurgião-dentista da estratégia de saúde da família','2232','Cirurgiões-dentistas','cirurgiao dentista da estrategia de saude da familia cirurgioes dentistas'),
  ('223305','Médico veterinário','2233','Veterinários e zootecnistas','medico veterinario veterinarios e zootecnistas medico veterinario de saude publica medico veterinario sanitarista veterinario'),
  ('223310','Zootecnista','2233','Veterinários e zootecnistas','zootecnista veterinarios e zootecnistas'),
  ('223405','Farmacêutico','2234','Farmacêuticos','farmaceutico farmaceuticos farmaceutico auditor farmaceutico de manipulacao farmaceutico em atencao farmaceutica farmaceutico em biofarmacia farmaceutico em biosseguranca farmaceutico em cosmetologia farmaceutico em farmacia comunitaria farmaceutico em farmacia veterinaria farmaceutico em farmacocinetica clinica farmaceutico em farmacotecnica farmaceutico farmacologista farmaceutico magistral');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223415','Farmacêutico analista clínico','2234','Farmacêuticos','farmaceutico analista clinico farmaceuticos farmaceutico analista clinico bioquimico farmaceutico em analises clinicas farmaceutico em bacteriologia clinica farmaceutico em banco de materiais biologicos farmaceutico em banco de orgaos tecidos e celulas farmaceutico em banco de sangue farmaceutico em banco de semem farmaceutico em biologia molecular farmaceutico em bioquimica clinica farmaceutico em citogenetica farmaceutico em citologia clinica e diagnostica farmaceutico em citopatologia farmaceutico em citoquimica farmaceutico em genetica farmaceutico em hematologia clinica farmaceutico em hemoterapia farmaceutico em histocompatibilidade farmaceutico em histoquimica farmaceutico em imunocitoquimica farmaceutico em imunogenetica farmaceutico em imunologia clinica farmaceutico em imunopatologia farmaceutico em micologia clinica farmaceutico em microbiologia clinica farmaceutico em parasitologia clinica farmaceutico em virologia clinica'),
  ('223420','Farmacêutico de alimentos','2234','Farmacêuticos','farmaceutico de alimentos farmaceuticos farmaceutico bromatologista farmaceutico em alimentos funcionais e nutraceuticos farmaceutico em analise de alimentos farmaceutico em banco de leite farmaceutico em controle de qualidade de alimentos farmaceutico em industria de alimentos farmaceutico em microbiologia de alimentos farmaceutico em nutricao animal farmaceutico em pesquisa e desenvolvimento de alimentos farmaceutico em producao de alimentos'),
  ('223425','Farmacêutico práticas integrativas e complementares','2234','Farmacêuticos','farmaceutico praticas integrativas e complementares farmaceuticos farmaceutico acupunturista farmaceutico antroposofico farmaceutico em plantas medicinais e fitoterapia farmaceutico em termalismo social crenoterapia farmaceutico fitoterapeuta farmaceutico homeopata'),
  ('223430','Farmacêutico em saúde pública','2234','Farmacêuticos','farmaceutico em saude publica farmaceuticos farmaceutico em controle de qualidade e tratamento de agua farmaceutico em controle de vetores e pragas urbanas farmaceutico em estrategia da saude da familia farmaceutico em farmacia publica farmaceutico em farmacoepidemiologia farmaceutico em farmacovigilancia farmaceutico em gerenciamento dos residuos em servicos de saude farmaceutico em gestao ambiental farmaceutico em gestao de assistencia farmaceutica farmaceutico em saude ambiental farmaceutico em saude ocupacional farmaceutico em seguranca do trabalho farmaceutico em vigilancia epidemiologica'),
  ('223440','Farmacêutico toxicologista','2234','Farmacêuticos','farmaceutico toxicologista farmaceuticos farmaceutica criminalista farmaceutico em analise de solo farmaceutico em toxicologia ambiental farmaceutico em toxicologia analitica farmaceutico em toxicologia clinica farmaceutico em toxicologia de alimentos farmaceutico em toxicologia de cosmeticos farmaceutico em toxicologia de emergencia farmaceutico em toxicologia de medicamentos farmaceutico em toxicologia desportiva farmaceutico em toxicologia experimental farmaceutico em toxicologia forense farmaceutico em toxicologia ocupacional farmaceutico em toxicologia veterinaria'),
  ('223445','Farmacêutico hospitalar e clínico','2234','Farmacêuticos','farmaceutico hospitalar e clinico farmaceuticos farmaceutico clinico farmaceutico clinico domiciliar farmaceutico clinico em cardiologia farmaceutico clinico em cuidados paliativos farmaceutico clinico em famarcocinetica clinica farmaceutico clinico em farmacovigilancia farmaceutico clinico em geriatria farmaceutico clinico em hematologia farmaceutico clinico em oncologia farmaceutico clinico em pediatria farmaceutico clinico em reumatologia farmaceutico clinico em terapia antineoplasica farmaceutico em assistencia domiciliar farmaceutico em cuidados paliativos farmaceutico em gases e misturas de usos terapeuticos farmaceutico em homecare farmaceutico em homoderivados farmaceutico em nutricao parenteral farmaceutico em pesquisas clinicas farmaceutico em radioisotopos farmaceutico nuclear farmaceutico pre hospitalar em servicos de urgencia e emergencia radiofarmaceutico'),
  ('223505','Enfermeiro','2235','Enfermeiros e afins','enfermeiro enfermeiros e afins'),
  ('223510','Enfermeiro auditor','2235','Enfermeiros e afins','enfermeiro auditor enfermeiros e afins'),
  ('223515','Enfermeiro de bordo','2235','Enfermeiros e afins','enfermeiro de bordo enfermeiros e afins'),
  ('223520','Enfermeiro de centro cirúrgico','2235','Enfermeiros e afins','enfermeiro de centro cirurgico enfermeiros e afins instrumentador cirurgico enfermeiro');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223525','Enfermeiro de terapia intensiva','2235','Enfermeiros e afins','enfermeiro de terapia intensiva enfermeiros e afins enfermeiro intensivista'),
  ('223530','Enfermeiro do trabalho','2235','Enfermeiros e afins','enfermeiro do trabalho enfermeiros e afins'),
  ('223535','Enfermeiro nefrologista','2235','Enfermeiros e afins','enfermeiro nefrologista enfermeiros e afins'),
  ('223540','Enfermeiro neonatologista','2235','Enfermeiros e afins','enfermeiro neonatologista enfermeiros e afins enfermeiro de bercario'),
  ('223545','Enfermeiro obstétrico','2235','Enfermeiros e afins','enfermeiro obstetrico enfermeiros e afins enfermeira parteira'),
  ('223550','Enfermeiro psiquiátrico','2235','Enfermeiros e afins','enfermeiro psiquiatrico enfermeiros e afins'),
  ('223555','Enfermeiro puericultor e pediátrico','2235','Enfermeiros e afins','enfermeiro puericultor e pediatrico enfermeiros e afins'),
  ('223560','Enfermeiro sanitarista','2235','Enfermeiros e afins','enfermeiro sanitarista enfermeiros e afins enfermeiro de saude publica'),
  ('223565','Enfermeiro da estratégia de saúde da família','2235','Enfermeiros e afins','enfermeiro da estrategia de saude da familia enfermeiros e afins'),
  ('223570','Perfusionista','2235','Enfermeiros e afins','perfusionista enfermeiros e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223575','Obstetriz','2235','Enfermeiros e afins','obstetriz enfermeiros e afins parteira profissional'),
  ('223580','Enfermeiro estomaterapeuta','2235','Enfermeiros e afins','enfermeiro estomaterapeuta enfermeiros e afins'),
  ('223585','Enfermeiro forense','2235','Enfermeiros e afins','enfermeiro forense enfermeiros e afins'),
  ('223605','Fisioterapeuta geral','2236','Fisioterapeutas','fisioterapeuta geral fisioterapeutas'),
  ('223625','Fisioterapeuta respiratória','2236','Fisioterapeutas','fisioterapeuta respiratoria fisioterapeutas'),
  ('223630','Fisioterapeuta neurofuncional','2236','Fisioterapeutas','fisioterapeuta neurofuncional fisioterapeutas'),
  ('223635','Fisioterapeuta traumato-ortopédica funcional','2236','Fisioterapeutas','fisioterapeuta traumato ortopedica funcional fisioterapeutas'),
  ('223640','Fisioterapeuta osteopata','2236','Fisioterapeutas','fisioterapeuta osteopata fisioterapeutas'),
  ('223645','Fisioterapeuta quiropraxista','2236','Fisioterapeutas','fisioterapeuta quiropraxista fisioterapeutas'),
  ('223650','Fisioterapeuta acupunturista','2236','Fisioterapeutas','fisioterapeuta acupunturista fisioterapeutas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223655','Fisioterapeuta esportivo','2236','Fisioterapeutas','fisioterapeuta esportivo fisioterapeutas'),
  ('223660','Fisioterapeuta  do trabalho','2236','Fisioterapeutas','fisioterapeuta do trabalho fisioterapeutas'),
  ('223705','Dietista','2237','Nutricionistas','dietista nutricionistas auxiliar de dietista auxiliar de nutricao e dietetica'),
  ('223710','Nutricionista','2237','Nutricionistas','nutricionista nutricionistas nutricionista saude publica'),
  ('223810','Fonoaudiólogo geral','2238','Fonoaudiólogos','fonoaudiologo geral fonoaudiologos'),
  ('223815','Fonoaudiólogo educacional','2238','Fonoaudiólogos','fonoaudiologo educacional fonoaudiologos'),
  ('223820','Fonoaudiólogo em audiologia','2238','Fonoaudiólogos','fonoaudiologo em audiologia fonoaudiologos audiologista fonoaudiologo'),
  ('223825','Fonoaudiólogo em disfagia','2238','Fonoaudiólogos','fonoaudiologo em disfagia fonoaudiologos'),
  ('223830','Fonoaudiólogo em linguagem','2238','Fonoaudiólogos','fonoaudiologo em linguagem fonoaudiologos'),
  ('223835','Fonoaudiólogo em motricidade orofacial','2238','Fonoaudiólogos','fonoaudiologo em motricidade orofacial fonoaudiologos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('223840','Fonoaudiólogo em saúde coletiva','2238','Fonoaudiólogos','fonoaudiologo em saude coletiva fonoaudiologos'),
  ('223845','Fonoaudiólogo em voz','2238','Fonoaudiólogos','fonoaudiologo em voz fonoaudiologos'),
  ('223905','Terapeuta ocupacional','2239','Terapeutas ocupacionais, ortoptistas e psicomotricistas','terapeuta ocupacional terapeutas ocupacionais ortoptistas e psicomotricistas'),
  ('223910','Ortoptista','2239','Terapeutas ocupacionais, ortoptistas e psicomotricistas','ortoptista terapeutas ocupacionais ortoptistas e psicomotricistas'),
  ('223915','Psicomotricista','2239','Terapeutas ocupacionais, ortoptistas e psicomotricistas','psicomotricista terapeutas ocupacionais ortoptistas e psicomotricistas'),
  ('224105','Avaliador físico','2241','Profissionais da educação física','avaliador fisico profissionais da educacao fisica orientador fisiocorporal'),
  ('224110','Ludomotricista','2241','Profissionais da educação física','ludomotricista profissionais da educacao fisica cinesiologo ludomotricista'),
  ('224115','Preparador de atleta','2241','Profissionais da educação física','preparador de atleta profissionais da educacao fisica'),
  ('224120','Preparador físico','2241','Profissionais da educação física','preparador fisico profissionais da educacao fisica personal treanning preparador fisiocorporal'),
  ('224125','Técnico de desporto individual e coletivo (exceto futebol)','2241','Profissionais da educação física','tecnico de desporto individual e coletivo exceto futebol profissionais da educacao fisica treinador assistente de modalidade esportiva treinador auxiliar de modalidade esportiva treinador esportivo');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('224130','Técnico de laboratório e fiscalização desportiva','2241','Profissionais da educação física','tecnico de laboratorio e fiscalizacao desportiva profissionais da educacao fisica'),
  ('224135','Treinador profissional de futebol','2241','Profissionais da educação física','treinador profissional de futebol profissionais da educacao fisica auxiliar tecnico no futebol auxiliar tecnico nos esportes coordenador de futebol professor de futebol'),
  ('224140','Profissional de educação física na saúde','2241','Profissionais da educação física','profissional de educacao fisica na saude profissionais da educacao fisica'),
  ('225103','Médico infectologista','2251','Médicos clínicos','medico infectologista medicos clinicos infectologista medico de doencas infecciosas e parasitarias'),
  ('225105','Médico acupunturista','2251','Médicos clínicos','medico acupunturista medicos clinicos'),
  ('225106','Médico legista','2251','Médicos clínicos','medico legista medicos clinicos legista'),
  ('225109','Médico nefrologista','2251','Médicos clínicos','medico nefrologista medicos clinicos nefrologista'),
  ('225110','Médico alergista e imunologista','2251','Médicos clínicos','medico alergista e imunologista medicos clinicos alergista alergista e imunologista alergologista medico alergista medico imunologista'),
  ('225112','Médico neurologista','2251','Médicos clínicos','medico neurologista medicos clinicos medico neuropediatra neurologista neuropediatra'),
  ('225115','Médico angiologista','2251','Médicos clínicos','medico angiologista medicos clinicos angiologista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225118','Médico nutrologista','2251','Médicos clínicos','medico nutrologista medicos clinicos medico nutrologo nutrologista'),
  ('225120','Médico cardiologista','2251','Médicos clínicos','medico cardiologista medicos clinicos cardiologista medico do coracao'),
  ('225121','Médico oncologista clínico','2251','Médicos clínicos','medico oncologista clinico medicos clinicos cancerologista clinico medico cancerologista clinico oncologista clinico'),
  ('225122','Médico cancerologista pediátrico','2251','Médicos clínicos','medico cancerologista pediatrico medicos clinicos'),
  ('225124','Médico pediatra','2251','Médicos clínicos','medico pediatra medicos clinicos hebeatra medico de crianca neonatologista pediatra'),
  ('225125','Médico clínico','2251','Médicos clínicos','medico clinico medicos clinicos clinico geral medico clinico geral medico especialista em clinica medica medico especialista em medicina interna medico internista'),
  ('225127','Médico pneumologista','2251','Médicos clínicos','medico pneumologista medicos clinicos medico pneumotisiologista pneumologista pneumotisiologista tisiologista'),
  ('225130','Médico de família e comunidade','2251','Médicos clínicos','medico de familia e comunidade medicos clinicos medico comunitario medico de familia'),
  ('225133','Médico psiquiatra','2251','Médicos clínicos','medico psiquiatra medicos clinicos medico psicanalista medico psicoterapeuta neuropsiquiatra psiquiatra'),
  ('225135','Médico dermatologista','2251','Médicos clínicos','medico dermatologista medicos clinicos dermatologista hansenologo');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225136','Médico reumatologista','2251','Médicos clínicos','medico reumatologista medicos clinicos reumatologista'),
  ('225139','Médico sanitarista','2251','Médicos clínicos','medico sanitarista medicos clinicos epidemiologista medico de saude publica medico epidemiologista medico higienista'),
  ('225140','Médico do trabalho','2251','Médicos clínicos','medico do trabalho medicos clinicos'),
  ('225142','Médico da estratégia de saúde da família','2251','Médicos clínicos','medico da estrategia de saude da familia medicos clinicos'),
  ('225145','Médico em medicina de tráfego','2251','Médicos clínicos','medico em medicina de trafego medicos clinicos medico do trafego'),
  ('225148','Médico anatomopatologista','2251','Médicos clínicos','medico anatomopatologista medicos clinicos'),
  ('225150','Médico em medicina intensiva','2251','Médicos clínicos','medico em medicina intensiva medicos clinicos ceteista intensivista'),
  ('225151','Médico anestesiologista','2251','Médicos clínicos','medico anestesiologista medicos clinicos anestesiologista anestesista medico anestesista'),
  ('225154','Médico antroposófico','2251','Médicos clínicos','medico antroposofico medicos clinicos'),
  ('225155','Médico endocrinologista e metabologista','2251','Médicos clínicos','medico endocrinologista e metabologista medicos clinicos diabetologo endocrinologista medico endocrinologista medico metabolista metabolista metabologista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225160','Médico fisiatra','2251','Médicos clínicos','medico fisiatra medicos clinicos fisiatra'),
  ('225165','Médico gastroenterologista','2251','Médicos clínicos','medico gastroenterologista medicos clinicos gastroenterologista'),
  ('225170','Médico generalista','2251','Médicos clínicos','medico generalista medicos clinicos medico alopata medico em medicina interna medico militar'),
  ('225175','Médico geneticista','2251','Médicos clínicos','medico geneticista medicos clinicos'),
  ('225180','Médico geriatra','2251','Médicos clínicos','medico geriatra medicos clinicos geriatra gerontologista gerontologo'),
  ('225185','Médico hematologista','2251','Médicos clínicos','medico hematologista medicos clinicos hematologista'),
  ('225195','Médico homeopata','2251','Médicos clínicos','medico homeopata medicos clinicos'),
  ('225203','Médico em cirurgia vascular','2252','Médicos em especialidades cirúrgicas','medico em cirurgia vascular medicos em especialidades cirurgicas cirurgiao vascular'),
  ('225210','Médico cirurgião cardiovascular','2252','Médicos em especialidades cirúrgicas','medico cirurgiao cardiovascular medicos em especialidades cirurgicas cirurgiao cardiovascular'),
  ('225215','Médico cirurgião de cabeça e pescoço','2252','Médicos em especialidades cirúrgicas','medico cirurgiao de cabeca e pescoco medicos em especialidades cirurgicas cirurgiao de cabeca e pescoco');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225220','Médico cirurgião do aparelho digestivo','2252','Médicos em especialidades cirúrgicas','medico cirurgiao do aparelho digestivo medicos em especialidades cirurgicas cirurgiao do aparelho digestivo cirurgiao gastroenterologico'),
  ('225225','Médico cirurgião geral','2252','Médicos em especialidades cirúrgicas','medico cirurgiao geral medicos em especialidades cirurgicas cirurgiao cirurgiao geral medico cirurgiao'),
  ('225230','Médico cirurgião pediátrico','2252','Médicos em especialidades cirúrgicas','medico cirurgiao pediatrico medicos em especialidades cirurgicas cirurgiao pediatrico'),
  ('225235','Médico cirurgião plástico','2252','Médicos em especialidades cirúrgicas','medico cirurgiao plastico medicos em especialidades cirurgicas cirurgiao plastico'),
  ('225240','Médico cirurgião torácico','2252','Médicos em especialidades cirúrgicas','medico cirurgiao toracico medicos em especialidades cirurgicas cirurgiao toracico'),
  ('225250','Médico ginecologista e obstetra','2252','Médicos em especialidades cirúrgicas','medico ginecologista e obstetra medicos em especialidades cirurgicas cirurgiao ginecologico ginecologista medico de mulheres medico ginecologista medico obstetra obstetra tocoginecologista'),
  ('225255','Médico mastologista','2252','Médicos em especialidades cirúrgicas','medico mastologista medicos em especialidades cirurgicas cirurgiao de mama cirurgiao mastologista mastologista'),
  ('225260','Médico neurocirurgião','2252','Médicos em especialidades cirúrgicas','medico neurocirurgiao medicos em especialidades cirurgicas medico neurocirurgiao pediatrico neurocirurgiao neurocirurgiao pediatrico'),
  ('225265','Médico oftalmologista','2252','Médicos em especialidades cirúrgicas','medico oftalmologista medicos em especialidades cirurgicas cirurgiao oftalmologico oculista oftalmologista'),
  ('225270','Médico ortopedista e traumatologista','2252','Médicos em especialidades cirúrgicas','medico ortopedista e traumatologista medicos em especialidades cirurgicas cirurgiao ortopedista cirurgiao traumatologista medico ortopedista medico traumatologista ortopedista traumatologista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225275','Médico otorrinolaringologista','2252','Médicos em especialidades cirúrgicas','medico otorrinolaringologista medicos em especialidades cirurgicas cirurgiao otorrinolaringologista foniatra medico foniatra otorrino otorrinolaringologista'),
  ('225280','Médico coloproctologista','2252','Médicos em especialidades cirúrgicas','medico coloproctologista medicos em especialidades cirurgicas cirurgiao proctologista coloproctologista medico proctologista proctologista'),
  ('225285','Médico urologista','2252','Médicos em especialidades cirúrgicas','medico urologista medicos em especialidades cirurgicas andrologista cirurgiao urologico cirurgiao urologista urologista'),
  ('225290','Médico cancerologista cirurgíco','2252','Médicos em especialidades cirúrgicas','medico cancerologista cirurgico medicos em especialidades cirurgicas medico oncologista cirurgico oncologista cirurgico'),
  ('225295','Médico cirurgião da mão','2252','Médicos em especialidades cirúrgicas','medico cirurgiao da mao medicos em especialidades cirurgicas cirurgiao da mao'),
  ('225305','Médico citopatologista','2253','Médicos em medicina diagnóstica e terapêutica','medico citopatologista medicos em medicina diagnostica e terapeutica citopatologista'),
  ('225310','Médico em endoscopia','2253','Médicos em medicina diagnóstica e terapêutica','medico em endoscopia medicos em medicina diagnostica e terapeutica endoscopista medico broncoesofagologista medico broncoscopista medico endoscopista'),
  ('225315','Médico em medicina nuclear','2253','Médicos em medicina diagnóstica e terapêutica','medico em medicina nuclear medicos em medicina diagnostica e terapeutica medico nuclear'),
  ('225320','Médico em radiologia e diagnóstico por imagem','2253','Médicos em medicina diagnóstica e terapêutica','medico em radiologia e diagnostico por imagem medicos em medicina diagnostica e terapeutica imaginologista medico radiologista radiologista'),
  ('225325','Médico patologista','2253','Médicos em medicina diagnóstica e terapêutica','medico patologista medicos em medicina diagnostica e terapeutica medico anatomopatologista patologista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('225330','Médico radioterapeuta','2253','Médicos em medicina diagnóstica e terapêutica','medico radioterapeuta medicos em medicina diagnostica e terapeutica medico em radio oncologia medico em radioterapia radio oncologista radioterapeuta'),
  ('225335','Médico patologista clínico / medicina laboratorial','2253','Médicos em medicina diagnóstica e terapêutica','medico patologista clinico medicina laboratorial medicos em medicina diagnostica e terapeutica medico em medicina laboratorial medico laboratorista medico patologista clinico patologista clinico'),
  ('225340','Médico hemoterapeuta','2253','Médicos em medicina diagnóstica e terapêutica','medico hemoterapeuta medicos em medicina diagnostica e terapeutica hemoterapeuta medico em hemoterapia'),
  ('225345','Médico hiperbarista','2253','Médicos em medicina diagnóstica e terapêutica','medico hiperbarista medicos em medicina diagnostica e terapeutica medico em medicina hiperbarica medico hiperbaricista medico hiperbarico'),
  ('225350','Médico neurofisiologista clínico','2253','Médicos em medicina diagnóstica e terapêutica','medico neurofisiologista clinico medicos em medicina diagnostica e terapeutica medico neurofisiologista neurofisiologista clinico'),
  ('225355','Médico radiologista intervencionista','2253','Médicos em medicina diagnóstica e terapêutica','medico radiologista intervencionista medicos em medicina diagnostica e terapeutica intervencionista medico intervencionista radiologista intervencionista nao vascular radiologista intervencionista percutaneo radiologista intervencionista vascular'),
  ('226105','Quiropraxista','2261','Osteopatas e quiropraxistas','quiropraxista osteopatas e quiropraxistas'),
  ('226110','Osteopata','2261','Osteopatas e quiropraxistas','osteopata osteopatas e quiropraxistas'),
  ('226305','Musicoterapeuta','2263','Profissionais das terapias criativas,equoterápicas e naturológicas','musicoterapeuta profissionais das terapias criativas equoterapicas e naturologicas'),
  ('226310','Arteterapeuta','2263','Profissionais das terapias criativas,equoterápicas e naturológicas','arteterapeuta profissionais das terapias criativas equoterapicas e naturologicas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('226315','Equoterapeuta','2263','Profissionais das terapias criativas,equoterápicas e naturológicas','equoterapeuta profissionais das terapias criativas equoterapicas e naturologicas'),
  ('226320','Naturólogo','2263','Profissionais das terapias criativas,equoterápicas e naturológicas','naturologo profissionais das terapias criativas equoterapicas e naturologicas'),
  ('231105','Professor de nível superior na educação infantil (quatro a seis anos)','2311','Professores de nível superior na educação infantil','professor de nivel superior na educacao infantil quatro a seis anos professores de nivel superior na educacao infantil professor de ensino pre escolar professor de ensino pre primario'),
  ('231110','Professor de nível superior na educação infantil (zero a três anos)','2311','Professores de nível superior na educação infantil','professor de nivel superior na educacao infantil zero a tres anos professores de nivel superior na educacao infantil professor de creche professor de jardim de infancia nivel superior professor de maternal nivel superior professor de minimaternal'),
  ('231205','Professor da  educação de jovens e adultos do ensino fundamental (primeira a quarta série)','2312','Professores de nível superior do ensino fundamental (primeira a quarta séries)','professor da educacao de jovens e adultos do ensino fundamental primeira a quarta serie professores de nivel superior do ensino fundamental primeira a quarta series professor de suplencia do ensino fundamental primeira a quarta serie'),
  ('231210','Professor de nível superior do ensino fundamental (primeira a quarta série)','2312','Professores de nível superior do ensino fundamental (primeira a quarta séries)','professor de nivel superior do ensino fundamental primeira a quarta serie professores de nivel superior do ensino fundamental primeira a quarta series professor das series iniciais professor dos ciclos iniciais ensino fundamental'),
  ('231305','Professor de ciências exatas e naturais do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de ciencias exatas e naturais do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de ciencias na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie professor de ciencias naturais no ensino fundamental de 5 a 8 serie'),
  ('231310','Professor de educação artística do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de educacao artistica do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de artes do ensino fundamental de de 5 a 8 serie professor de artes na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie'),
  ('231315','Professor de educação física do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de educacao fisica do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de educacao fisica na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie'),
  ('231320','Professor de geografia do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de geografia do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de geografia na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('231325','Professor de história do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de historia do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de historia na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie'),
  ('231330','Professor de língua estrangeira moderna do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de lingua estrangeira moderna do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de lingua estrangeira moderna no ensino supletivo do ensino fundamental de 5 a 8 serie'),
  ('231335','Professor de língua portuguesa do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de lingua portuguesa do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de lingua portuguesa no ensino supletivo do ensino fundamental de 5 a 8 serie'),
  ('231340','Professor de matemática do ensino fundamental','2313','Professores de nível superior no ensino fundamental de quinta a oitava série','professor de matematica do ensino fundamental professores de nivel superior no ensino fundamental de quinta a oitava serie professor de matematica na educacao de jovens e adultos do ensino fundamental de 5 a 8 serie'),
  ('232105','Professor de artes no ensino médio','2321','Professores do ensino médio','professor de artes no ensino medio professores do ensino medio'),
  ('232110','Professor de biologia no ensino médio','2321','Professores do ensino médio','professor de biologia no ensino medio professores do ensino medio'),
  ('232115','Professor de disciplinas pedagógicas no ensino médio','2321','Professores do ensino médio','professor de disciplinas pedagogicas no ensino medio professores do ensino medio'),
  ('232120','Professor de educação física no ensino médio','2321','Professores do ensino médio','professor de educacao fisica no ensino medio professores do ensino medio'),
  ('232125','Professor de filosofia no ensino médio','2321','Professores do ensino médio','professor de filosofia no ensino medio professores do ensino medio'),
  ('232130','Professor de física no ensino médio','2321','Professores do ensino médio','professor de fisica no ensino medio professores do ensino medio');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('232135','Professor de geografia no ensino médio','2321','Professores do ensino médio','professor de geografia no ensino medio professores do ensino medio'),
  ('232140','Professor de história no ensino médio','2321','Professores do ensino médio','professor de historia no ensino medio professores do ensino medio'),
  ('232145','Professor de língua e literatura brasileira no ensino médio','2321','Professores do ensino médio','professor de lingua e literatura brasileira no ensino medio professores do ensino medio'),
  ('232150','Professor de língua estrangeira moderna no ensino médio','2321','Professores do ensino médio','professor de lingua estrangeira moderna no ensino medio professores do ensino medio'),
  ('232155','Professor de matemática no ensino médio','2321','Professores do ensino médio','professor de matematica no ensino medio professores do ensino medio'),
  ('232160','Professor de psicologia no ensino médio','2321','Professores do ensino médio','professor de psicologia no ensino medio professores do ensino medio'),
  ('232165','Professor de química no ensino médio','2321','Professores do ensino médio','professor de quimica no ensino medio professores do ensino medio'),
  ('232170','Professor de sociologia no ensino médio','2321','Professores do ensino médio','professor de sociologia no ensino medio professores do ensino medio'),
  ('233105','Professor da área de meio ambiente','2331','Professores do ensino profissional','professor da area de meio ambiente professores do ensino profissional'),
  ('233110','Professor de desenho técnico','2331','Professores do ensino profissional','professor de desenho tecnico professores do ensino profissional professor de ensino profissionalizante no ensino de nivel medio');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('233115','Professor de técnicas agrícolas','2331','Professores do ensino profissional','professor de tecnicas agricolas professores do ensino profissional'),
  ('233120','Professor de técnicas comerciais e secretariais','2331','Professores do ensino profissional','professor de tecnicas comerciais e secretariais professores do ensino profissional'),
  ('233125','Professor de técnicas de enfermagem','2331','Professores do ensino profissional','professor de tecnicas de enfermagem professores do ensino profissional'),
  ('233130','Professor de técnicas industriais','2331','Professores do ensino profissional','professor de tecnicas industriais professores do ensino profissional'),
  ('233135','Professor de tecnologia e cálculo técnico','2331','Professores do ensino profissional','professor de tecnologia e calculo tecnico professores do ensino profissional'),
  ('233205','Instrutor de aprendizagem e treinamento agropecuário','2332','Instrutores de ensino profissional','instrutor de aprendizagem e treinamento agropecuario instrutores de ensino profissional instrutor agricola instrutor de aprendizagem agropecuaria instrutor de treinamento agropecuario'),
  ('233215','Instrutor de aprendizagem e treinamento comercial','2332','Instrutores de ensino profissional','instrutor de aprendizagem e treinamento comercial instrutores de ensino profissional instrutor de aprendizagem comercial instrutor de treinamento comercial'),
  ('233220','Professor instrutor de ensino e aprendizagem agroflorestal','2332','Instrutores de ensino profissional','professor instrutor de ensino e aprendizagem agroflorestal instrutores de ensino profissional instrutor de aprendizagem agroindustrial e florestal'),
  ('233225','Professor instrutor de ensino e aprendizagem em serviços','2332','Instrutores de ensino profissional','professor instrutor de ensino e aprendizagem em servicos instrutores de ensino profissional instrutor de aprendizagem em comunicacao instrutor de aprendizagem em informatica instrutor de aprendizagem em transportes instrutor de informatica'),
  ('234105','Professor de matemática aplicada (no ensino superior)','2341','Professores de matemática, estatística e informática do ensino superior','professor de matematica aplicada no ensino superior professores de matematica estatistica e informatica do ensino superior professor de calculo numerico no ensino superior professor de matematica financeira no ensino superior professor de teoria matematica de sistemas no ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234110','Professor de matemática pura (no ensino superior)','2341','Professores de matemática, estatística e informática do ensino superior','professor de matematica pura no ensino superior professores de matematica estatistica e informatica do ensino superior professor de algebra linear no ensino superior professor de matematica no ensino superior'),
  ('234115','Professor de estatística (no ensino superior)','2341','Professores de matemática, estatística e informática do ensino superior','professor de estatistica no ensino superior professores de matematica estatistica e informatica do ensino superior professor de amostragem estatistica no ensino superior'),
  ('234120','Professor de computação (no ensino superior)','2341','Professores de matemática, estatística e informática do ensino superior','professor de computacao no ensino superior professores de matematica estatistica e informatica do ensino superior professor de informatica no ensino superior'),
  ('234125','Professor de pesquisa operacional (no ensino superior)','2341','Professores de matemática, estatística e informática do ensino superior','professor de pesquisa operacional no ensino superior professores de matematica estatistica e informatica do ensino superior'),
  ('234205','Professor de física (ensino superior)','2342','Professores de ciências físicas, químicas e afins do ensino superior','professor de fisica ensino superior professores de ciencias fisicas quimicas e afins do ensino superior'),
  ('234210','Professor de química (ensino superior)','2342','Professores de ciências físicas, químicas e afins do ensino superior','professor de quimica ensino superior professores de ciencias fisicas quimicas e afins do ensino superior professor de quimica inorganica ensino superior professor de quimica organica ensino superior'),
  ('234215','Professor de astronomia (ensino superior)','2342','Professores de ciências físicas, químicas e afins do ensino superior','professor de astronomia ensino superior professores de ciencias fisicas quimicas e afins do ensino superior'),
  ('234305','Professor de arquitetura','2343','Professores de arquitetura e urbanismo, engenharia, geofísica e geologia do ensino superior','professor de arquitetura professores de arquitetura e urbanismo engenharia geofisica e geologia do ensino superior'),
  ('234310','Professor de engenharia','2343','Professores de arquitetura e urbanismo, engenharia, geofísica e geologia do ensino superior','professor de engenharia professores de arquitetura e urbanismo engenharia geofisica e geologia do ensino superior'),
  ('234315','Professor de geofísica','2343','Professores de arquitetura e urbanismo, engenharia, geofísica e geologia do ensino superior','professor de geofisica professores de arquitetura e urbanismo engenharia geofisica e geologia do ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234320','Professor de geologia','2343','Professores de arquitetura e urbanismo, engenharia, geofísica e geologia do ensino superior','professor de geologia professores de arquitetura e urbanismo engenharia geofisica e geologia do ensino superior'),
  ('234405','Professor de ciências biológicas do ensino superior','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de ciencias biologicas do ensino superior professores de ciencias biologicas e da saude do ensino superior'),
  ('234410','Professor de educação física no ensino superior','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de educacao fisica no ensino superior professores de ciencias biologicas e da saude do ensino superior'),
  ('234415','Professor de enfermagem do ensino superior','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de enfermagem do ensino superior professores de ciencias biologicas e da saude do ensino superior'),
  ('234420','Professor de farmácia e bioquímica','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de farmacia e bioquimica professores de ciencias biologicas e da saude do ensino superior'),
  ('234425','Professor de fisioterapia','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de fisioterapia professores de ciencias biologicas e da saude do ensino superior'),
  ('234430','Professor de fonoaudiologia','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de fonoaudiologia professores de ciencias biologicas e da saude do ensino superior'),
  ('234435','Professor de medicina','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de medicina professores de ciencias biologicas e da saude do ensino superior professor de clinica cirurgica ensino superior professor de clinica medica ensino superior'),
  ('234440','Professor de medicina veterinária','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de medicina veterinaria professores de ciencias biologicas e da saude do ensino superior'),
  ('234445','Professor de nutrição','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de nutricao professores de ciencias biologicas e da saude do ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234450','Professor de odontologia','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de odontologia professores de ciencias biologicas e da saude do ensino superior'),
  ('234455','Professor de terapia ocupacional','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de terapia ocupacional professores de ciencias biologicas e da saude do ensino superior'),
  ('234460','Professor de zootecnia do ensino superior','2344','Professores de ciências biológicas e da saúde do ensino superior','professor de zootecnia do ensino superior professores de ciencias biologicas e da saude do ensino superior'),
  ('234505','Professor de ensino superior na área de didática','2345','Professores na área de formação pedagógica do ensino superior','professor de ensino superior na area de didatica professores na area de formacao pedagogica do ensino superior docente de ensino superior na area de didatica professor de didatica ensino superior professor universitario na area de didatica'),
  ('234510','Professor de ensino superior na área de orientação educacional','2345','Professores na área de formação pedagógica do ensino superior','professor de ensino superior na area de orientacao educacional professores na area de formacao pedagogica do ensino superior docente de ensino superior na area de orientacao educacional professor universitario na area de orientacao educacional'),
  ('234515','Professor de ensino superior na área de pesquisa educacional','2345','Professores na área de formação pedagógica do ensino superior','professor de ensino superior na area de pesquisa educacional professores na area de formacao pedagogica do ensino superior docente de ensino superior na area de pesquisa educacional professor de ensino superior na area de metodologia da pesquisa professor de ensino superior na area de metodologia da pesquisa em educacao professor de pesquisa educacional ensino superior professor universitario em metodologia de pesquisa em educacao professor universitario na area de pesquisa educacional'),
  ('234520','Professor de ensino superior na área de prática de ensino','2345','Professores na área de formação pedagógica do ensino superior','professor de ensino superior na area de pratica de ensino professores na area de formacao pedagogica do ensino superior docente do ensino superior na area de pratica de ensino professor de ensino superior na area de estagio supervisionado professor de ensino superior na area de pratica de ensino e estagio supervisionado professor de pratica de ensino ensino superior professor universitario de estagio supervisionado professor universitario de metodologia do ensino professor universitario na area de pratica de ensino'),
  ('234604','Professor de língua alemã','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua alema professores nas areas de lingua e literatura do ensino superior professor de alemao'),
  ('234608','Professor de língua italiana','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua italiana professores nas areas de lingua e literatura do ensino superior professor de italiano'),
  ('234612','Professor de língua francesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua francesa professores nas areas de lingua e literatura do ensino superior professor de frances');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234616','Professor de língua inglesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua inglesa professores nas areas de lingua e literatura do ensino superior professor de ingles'),
  ('234620','Professor de língua espanhola','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua espanhola professores nas areas de lingua e literatura do ensino superior professor de espanhol'),
  ('234624','Professor de língua portuguesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua portuguesa professores nas areas de lingua e literatura do ensino superior professor de portugues'),
  ('234628','Professor de literatura brasileira','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura brasileira professores nas areas de lingua e literatura do ensino superior'),
  ('234632','Professor de literatura portuguesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura portuguesa professores nas areas de lingua e literatura do ensino superior'),
  ('234636','Professor de literatura alemã','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura alema professores nas areas de lingua e literatura do ensino superior'),
  ('234640','Professor de literatura comparada','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura comparada professores nas areas de lingua e literatura do ensino superior'),
  ('234644','Professor de literatura espanhola','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura espanhola professores nas areas de lingua e literatura do ensino superior'),
  ('234648','Professor de literatura francesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura francesa professores nas areas de lingua e literatura do ensino superior'),
  ('234652','Professor de literatura inglesa','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura inglesa professores nas areas de lingua e literatura do ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234656','Professor de literatura italiana','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura italiana professores nas areas de lingua e literatura do ensino superior'),
  ('234660','Professor de literatura de línguas estrangeiras modernas','2346','Professores nas áreas de língua e literatura do ensino superior','professor de literatura de linguas estrangeiras modernas professores nas areas de lingua e literatura do ensino superior'),
  ('234664','Professor de outras línguas e literaturas','2346','Professores nas áreas de língua e literatura do ensino superior','professor de outras linguas e literaturas professores nas areas de lingua e literatura do ensino superior'),
  ('234668','Professor de línguas estrangeiras modernas','2346','Professores nas áreas de língua e literatura do ensino superior','professor de linguas estrangeiras modernas professores nas areas de lingua e literatura do ensino superior'),
  ('234672','Professor de lingüística e lingüística aplicada','2346','Professores nas áreas de língua e literatura do ensino superior','professor de linguistica e linguistica aplicada professores nas areas de lingua e literatura do ensino superior professor de linguistica professor de linguistica aplicada'),
  ('234676','Professor de filologia e crítica textual','2346','Professores nas áreas de língua e literatura do ensino superior','professor de filologia e critica textual professores nas areas de lingua e literatura do ensino superior professor de critica textual professor de filologia professor de filologia germanica professor de filologia portuguesa professor de filologia romanica professor de linguistica romanica'),
  ('234680','Professor de semiótica','2346','Professores nas áreas de língua e literatura do ensino superior','professor de semiotica professores nas areas de lingua e literatura do ensino superior'),
  ('234684','Professor de teoria da literatura','2346','Professores nas áreas de língua e literatura do ensino superior','professor de teoria da literatura professores nas areas de lingua e literatura do ensino superior'),
  ('234689','Professor de língua brasileira de sinais (libras)','2346','Professores nas áreas de língua e literatura do ensino superior','professor de lingua brasileira de sinais libras professores nas areas de lingua e literatura do ensino superior docente de ensino superior na area de lingua brasileira de sinais libras docente de magisterio superior de lingua brasileira de sinais libras'),
  ('234705','Professor de antropologia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de antropologia do ensino superior professores de ciencias humanas do ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234710','Professor de arquivologia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de arquivologia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234715','Professor de biblioteconomia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de biblioteconomia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234720','Professor de ciência política do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de ciencia politica do ensino superior professores de ciencias humanas do ensino superior'),
  ('234725','Professor de comunicação social do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de comunicacao social do ensino superior professores de ciencias humanas do ensino superior'),
  ('234730','Professor de direito do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de direito do ensino superior professores de ciencias humanas do ensino superior'),
  ('234735','Professor de filosofia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de filosofia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234740','Professor de geografia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de geografia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234745','Professor de história do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de historia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234750','Professor de jornalismo','2347','Professores de ciências humanas do ensino superior','professor de jornalismo professores de ciencias humanas do ensino superior'),
  ('234755','Professor de museologia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de museologia do ensino superior professores de ciencias humanas do ensino superior');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('234760','Professor de psicologia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de psicologia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234765','Professor de serviço social do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de servico social do ensino superior professores de ciencias humanas do ensino superior'),
  ('234770','Professor de sociologia do ensino superior','2347','Professores de ciências humanas do ensino superior','professor de sociologia do ensino superior professores de ciencias humanas do ensino superior'),
  ('234805','Professor de economia','2348','Professores de ciências econômicas, administrativas e contábeis do ensino superior','professor de economia professores de ciencias economicas administrativas e contabeis do ensino superior professor de desenvolvimento economico professor de econometria professor de economia brasileira professor de economia internacional professor de financas publicas professor de historia do pensamento economico professor de historia economica professor de macroeconomia professor de matematica financeira economia professor de microeconomia professor de pesquisa economica professor de teoria economica'),
  ('234810','Professor de administração','2348','Professores de ciências econômicas, administrativas e contábeis do ensino superior','professor de administracao professores de ciencias economicas administrativas e contabeis do ensino superior professor de administracao financeira professor de administracao publica professor de financas administracao professor de gestao administracao professor de marketing professor de matematica financeira administracao professor de organizacao e metodos administracao professor de planejamento e desenvolvimento professor de planejamento empresarial professor de teoria da administracao'),
  ('234815','Professor de contabilidade','2348','Professores de ciências econômicas, administrativas e contábeis do ensino superior','professor de contabilidade professores de ciencias economicas administrativas e contabeis do ensino superior professor de analise de custos professor de auditoria contabil professor de contabilidade bancaria professor de contabilidade financeira professor de contabilidade industrial professor de contabilidade internacional professor de contabilidade publica professor de contabilidade societaria professor de pericia contabil'),
  ('234905','Professor de artes do espetáculo no ensino superior','2349','Professores de artes do ensino superior','professor de artes do espetaculo no ensino superior professores de artes do ensino superior professor de artes cenicas no ensino superior professor de circo no ensino superior professor de danca no ensino superior professor de performance no ensino superior professor de teatro no ensino superior professor de teatro educacao no ensino superior'),
  ('234910','Professor de artes visuais no ensino superior (artes plásticas e multimídia)','2349','Professores de artes do ensino superior','professor de artes visuais no ensino superior artes plasticas e multimidia professores de artes do ensino superior'),
  ('234915','Professor de música no ensino superior','2349','Professores de artes do ensino superior','professor de musica no ensino superior professores de artes do ensino superior'),
  ('239205','Professor de alunos com deficiência auditiva e surdos','2392','Professores de educação especial','professor de alunos com deficiencia auditiva e surdos professores de educacao especial pedagogo em educacao especial de surdos pedagogo especializado em deficientes da audio comunicacao professor de lingua portuguesa na modalidade escrita ensino especial professor de alunos com disturbios da audio comunicacao professor de estimulacao da lingua portuguesa modalidade oral ensino especial professor especializado em deficiencia auditiva e surdos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('239210','Professor de alunos com deficiência física','2392','Professores de educação especial','professor de alunos com deficiencia fisica professores de educacao especial pedagogo especializado em deficiencia fisica professor na area de deficiencia fisica'),
  ('239215','Professor de alunos com deficiência mental','2392','Professores de educação especial','professor de alunos com deficiencia mental professores de educacao especial pedagogo especializado em deficiencia mental professor de alunos com deficiencias mentais professor especializado em excepcionais'),
  ('239220','Professor de alunos com deficiência múltipla','2392','Professores de educação especial','professor de alunos com deficiencia multipla professores de educacao especial professor de aluno surdo cego professor de ensino especial na area de deficiencia multipla professor em educacao especial de dmu deficiencias multiplas'),
  ('239225','Professor de alunos com deficiência visual','2392','Professores de educação especial','professor de alunos com deficiencia visual professores de educacao especial monitor de braile pedagogo em educacao especial de cegos professor de braile professor de cegos professor de orientacao e mobilidade de cegos professor de reabilitacao funcional de cego professor de reabilitacao visual professor de soroba'),
  ('239405','Coordenador pedagógico','2394','Programadores, avaliadores e orientadores de ensino','coordenador pedagogico programadores avaliadores e orientadores de ensino auxiliar de coordenacao de ensino fundamental de primeira a quarta series auxiliar de coordenador escolar coordenador auxiliar de curso coordenador de disciplina e area de estudo coordenador de ensino coordenador escolar'),
  ('239410','Orientador educacional','2394','Programadores, avaliadores e orientadores de ensino','orientador educacional programadores avaliadores e orientadores de ensino auxiliar de orientacao educacional orientador de disciplina e area de estudo orientador de ensino orientador escolar orientador profissional orientador vocacional e profissional professor de orientacao educacional tecnico de orientacao profissional'),
  ('239415','Pedagogo','2394','Programadores, avaliadores e orientadores de ensino','pedagogo programadores avaliadores e orientadores de ensino auxiliar de orientacao pedagogica auxiliar de orientacao pedagogica em educacao fundamental de primeira a quarta series coordenador de orientacao pedagogica coordenador de servico de orientacao pedagogica'),
  ('239420','Professor de técnicas e recursos audiovisuais','2394','Programadores, avaliadores e orientadores de ensino','professor de tecnicas e recursos audiovisuais programadores avaliadores e orientadores de ensino'),
  ('239425','Psicopedagogo','2394','Programadores, avaliadores e orientadores de ensino','psicopedagogo programadores avaliadores e orientadores de ensino'),
  ('239435','Designer educacional','2394','Programadores, avaliadores e orientadores de ensino','designer educacional programadores avaliadores e orientadores de ensino desenhista instrucional designer instrucional projetista instrucional');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('239440','Neuropsicopedagogo clinico','2394','Programadores, avaliadores e orientadores de ensino','neuropsicopedagogo clinico programadores avaliadores e orientadores de ensino'),
  ('239445','Neuropsicopedagogo institucional','2394','Programadores, avaliadores e orientadores de ensino','neuropsicopedagogo institucional programadores avaliadores e orientadores de ensino'),
  ('241005','Advogado','2410','Advogados','advogado advogados advogado generalista assistente juridico'),
  ('241010','Advogado de empresa','2410','Advogados','advogado de empresa advogados advogado empresarial'),
  ('241015','Advogado (direito civil)','2410','Advogados','advogado direito civil advogados advogado civilista advogado comercial advogado contratualista advogado direito de familia e sucessoes'),
  ('241020','Advogado (direito público)','2410','Advogados','advogado direito publico advogados advogado constitucionalista advogado direito administrativo advogado fiscal direito fiscal advogado previdenciario advogado tributarista'),
  ('241025','Advogado (direito penal)','2410','Advogados','advogado direito penal advogados advogado criminalista criminalista penalista'),
  ('241030','Advogado (áreas especiais)','2410','Advogados','advogado areas especiais advogados advogado abuso do poder economico advogado aeroespacial advogado agente de propriedade industrial advogado ambientalista advogado arbitragem advogado biodireito advogado concorrencia desleal advogado desportivo advogado direito internacional advogado direitos da crianca e do adolescente advogado direitos do consumidor advogado energia eletrica advogado propriedade intelectual advogado recursos hidricos e minerais advogado telecomunicacoes advogados direito eletronico'),
  ('241035','Advogado (direito do trabalho)','2410','Advogados','advogado direito do trabalho advogados advogado trabalhista'),
  ('241040','Consultor jurídico','2410','Advogados','consultor juridico advogados assessor juridico consultor jurisconsulto jurista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('241205','Advogado da união','2412','Procuradores e advogados públicos','advogado da uniao procuradores e advogados publicos'),
  ('241210','Procurador autárquico','2412','Procuradores e advogados públicos','procurador autarquico procuradores e advogados publicos'),
  ('241215','Procurador da fazenda nacional','2412','Procuradores e advogados públicos','procurador da fazenda nacional procuradores e advogados publicos procurador distrital procurador na justica'),
  ('241220','Procurador do estado','2412','Procuradores e advogados públicos','procurador do estado procuradores e advogados publicos'),
  ('241225','Procurador do município','2412','Procuradores e advogados públicos','procurador do municipio procuradores e advogados publicos procurador municipal'),
  ('241230','Procurador federal','2412','Procuradores e advogados públicos','procurador federal procuradores e advogados publicos'),
  ('241235','Procurador fundacional','2412','Procuradores e advogados públicos','procurador fundacional procuradores e advogados publicos procurador de fundacao'),
  ('241305','Oficial de registro de contratos marítimos','2413','Tabeliães e registradores','oficial de registro de contratos maritimos tabeliaes e registradores registrador de contratos maritimos tabeliao de contratos maritimos'),
  ('241310','Oficial do registro civil de pessoas jurídicas','2413','Tabeliães e registradores','oficial do registro civil de pessoas juridicas tabeliaes e registradores registrador civil de pessoas juridicas'),
  ('241315','Oficial do registro civil de pessoas naturais','2413','Tabeliães e registradores','oficial do registro civil de pessoas naturais tabeliaes e registradores registrador civil de pessoas naturais');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('241320','Oficial do registro de distribuições','2413','Tabeliães e registradores','oficial do registro de distribuicoes tabeliaes e registradores'),
  ('241325','Oficial do registro de imóveis','2413','Tabeliães e registradores','oficial do registro de imoveis tabeliaes e registradores registrador imobiliario'),
  ('241330','Oficial do registro de títulos e documentos','2413','Tabeliães e registradores','oficial do registro de titulos e documentos tabeliaes e registradores registrador de titulos e documentos'),
  ('241335','Tabelião de notas','2413','Tabeliães e registradores','tabeliao de notas tabeliaes e registradores notario'),
  ('241340','Tabelião de protestos','2413','Tabeliães e registradores','tabeliao de protestos tabeliaes e registradores tabeliao de protesto de letras e titulos'),
  ('241405','Conselheiro julgador','2414','Conselheiros julgadores','conselheiro julgador conselheiros julgadores conselheiro classista conselheiro julgador relator conselheiro relator juiz administrativo juiz de impostos e tributos'),
  ('242205','Procurador da república','2422','Membros do ministério público','procurador da republica membros do ministerio publico'),
  ('242210','Procurador de justiça','2422','Membros do ministério público','procurador de justica membros do ministerio publico'),
  ('242215','Procurador de justiça militar','2422','Membros do ministério público','procurador de justica militar membros do ministerio publico'),
  ('242220','Procurador do trabalho','2422','Membros do ministério público','procurador do trabalho membros do ministerio publico');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('242225','Procurador regional da república','2422','Membros do ministério público','procurador regional da republica membros do ministerio publico'),
  ('242230','Procurador regional do trabalho','2422','Membros do ministério público','procurador regional do trabalho membros do ministerio publico'),
  ('242235','Promotor de justiça','2422','Membros do ministério público','promotor de justica membros do ministerio publico'),
  ('242240','Subprocurador de justiça militar','2422','Membros do ministério público','subprocurador de justica militar membros do ministerio publico'),
  ('242245','Subprocurador-geral da república','2422','Membros do ministério público','subprocurador geral da republica membros do ministerio publico'),
  ('242250','Subprocurador-geral do trabalho','2422','Membros do ministério público','subprocurador geral do trabalho membros do ministerio publico'),
  ('242305','Delegado de polícia','2423','Delegados de polícia','delegado de policia delegados de policia autoridade policial delegado delegado distrital de policia delegado regional de policia'),
  ('242405','Defensor público','2424','Defensores públicos e procuradores da assistência judiciária','defensor publico defensores publicos e procuradores da assistencia judiciaria defensor publico estadual defensor publico federal'),
  ('242410','Procurador da assistência judiciária','2424','Defensores públicos e procuradores da assistência judiciária','procurador da assistencia judiciaria defensores publicos e procuradores da assistencia judiciaria'),
  ('242905','Oficial de inteligência','2429','Profissionais da inteligência','oficial de inteligencia profissionais da inteligencia');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('242910','Oficial técnico de inteligência','2429','Profissionais da inteligência','oficial tecnico de inteligencia profissionais da inteligencia analista de suporte a inteligencia grupo apoio analista tecnico em inteligencia grupo informacoes'),
  ('251105','Antropólogo','2511','Profissionais em pesquisa e análise antropológica sociológica','antropologo profissionais em pesquisa e analise antropologica sociologica paleetnologo'),
  ('251110','Arqueólogo','2511','Profissionais em pesquisa e análise antropológica sociológica','arqueologo profissionais em pesquisa e analise antropologica sociologica'),
  ('251115','Cientista político','2511','Profissionais em pesquisa e análise antropológica sociológica','cientista politico profissionais em pesquisa e analise antropologica sociologica cientista social'),
  ('251120','Sociólogo','2511','Profissionais em pesquisa e análise antropológica sociológica','sociologo profissionais em pesquisa e analise antropologica sociologica'),
  ('251205','Economista','2512','Economistas','economista economistas analista de economia internacional analista de estudos economicos analista de mercado de trabalho economista analista de mercado e produtos economista analista de mercado internacional analista de mercadologia economista analista economico arbitro economico mediador economico perito economico pesquisador economico'),
  ('251215','Economista financeiro','2512','Economistas','economista financeiro economistas analista de controle orcamentario economista analista de credito economista analista de fundos de investimento analista de subscricao de titulos analista economico financeiro analista financeiro economista'),
  ('251225','Economista do setor público','2512','Economistas','economista do setor publico economistas analista de controle e gestao economista analista de financas publicas economista analista de politicas publicas economista analista fiscal economista analista tributario economista'),
  ('251230','Economista ambiental','2512','Economistas','economista ambiental economistas analista de ecodesenvolvimento economista analista de impactos ambientais economista analista de meio ambiente economista analista de recursos naturais economista'),
  ('251235','Economista regional e urbano','2512','Economistas','economista regional e urbano economistas analista de desenvolvimento regional economista economista urbano');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('251305','Geógrafo','2513','Profissionais em pesquisa e análise geográfica','geografo profissionais em pesquisa e analise geografica'),
  ('251405','Filósofo','2514','Filósofos','filosofo filosofos'),
  ('251505','Psicólogo educacional','2515','Psicólogos e psicanalistas','psicologo educacional psicologos e psicanalistas psicologo da educacao psicologo escolar'),
  ('251510','Psicólogo clínico','2515','Psicólogos e psicanalistas','psicologo clinico psicologos e psicanalistas psicologo da saude psicoterapeuta terapeuta'),
  ('251515','Psicólogo do esporte','2515','Psicólogos e psicanalistas','psicologo do esporte psicologos e psicanalistas psicologo desportivo'),
  ('251520','Psicólogo hospitalar','2515','Psicólogos e psicanalistas','psicologo hospitalar psicologos e psicanalistas'),
  ('251525','Psicólogo jurídico','2515','Psicólogos e psicanalistas','psicologo juridico psicologos e psicanalistas psicologo criminal psicologo forense'),
  ('251530','Psicólogo social','2515','Psicólogos e psicanalistas','psicologo social psicologos e psicanalistas'),
  ('251535','Psicólogo do trânsito','2515','Psicólogos e psicanalistas','psicologo do transito psicologos e psicanalistas'),
  ('251540','Psicólogo do trabalho','2515','Psicólogos e psicanalistas','psicologo do trabalho psicologos e psicanalistas psicologo organizacional');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('251545','Neuropsicólogo','2515','Psicólogos e psicanalistas','neuropsicologo psicologos e psicanalistas'),
  ('251550','Psicanalista','2515','Psicólogos e psicanalistas','psicanalista psicologos e psicanalistas analista psicanalise'),
  ('251555','Psicólogo acupunturista','2515','Psicólogos e psicanalistas','psicologo acupunturista psicologos e psicanalistas'),
  ('251605','Assistente social','2516','Assistentes sociais e economistas domésticos','assistente social assistentes sociais e economistas domesticos'),
  ('251610','Economista doméstico','2516','Assistentes sociais e economistas domésticos','economista domestico assistentes sociais e economistas domesticos'),
  ('252105','Administrador','2521','Administradores','administrador administradores administrador de empresas administrador de marketing administrador de orcamento administrador de patrimonio administrador de pequena e media empresa administrador de recursos humanos administrador de recursos tecnologicos administrador financeiro administrador hospitalar administrador publico analista administrativo consultor administrativo consultor de organizacao gestor publico administrador'),
  ('252205','Auditor (contadores e afins)','2522','Contadores e afins','auditor contadores e afins contadores e afins auditor contabil auditor de contabilidade e orcamento auditor externo contadores e afins auditor financeiro auditor fiscal em contabilidade auditor independente contadores e afins auditor interno contadores e afins inspetor de auditoria'),
  ('252210','Contador','2522','Contadores e afins','contador contadores e afins administrador de contadorias e registros fiscais analista contabil analista de balanco analista de contabilidade analista de contas analista de contas a pagar analista de custos assistente de contabilidade industrial assistente de contador de custos assistente de contadoria fiscal assistente de controladoria contabilista contador judicial controller contador coordenador de contabilidade especialista contabil gerente de contabilidade inspetor de agencia bancaria subcontador supervisor de contabilidade tecnico de controladoria'),
  ('252215','Perito contábil','2522','Contadores e afins','perito contabil contadores e afins perito assistente contador perito contador perito de balanco perito liquidador contador'),
  ('252305','Secretária(o) executiva(o)','2523','Secretárias(os) executivas(os) e afins','secretaria o executiva o secretarias os executivas os e afins assessor de diretoria assessor de presidencia assistente de diretoria assistente de presidencia auxiliar administrativo de diretoria auxiliar administrativo de presidencia secretario de diretoria secretario de gabinete secretario de presidencia secretario pleno secretario senior tecnologo em secretariado');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('252310','Secretário  bilíngüe','2523','Secretárias(os) executivas(os) e afins','secretario bilingue secretarias os executivas os e afins assessor bilingue assistente bilingue auxiliar administrativo bilingue secretario bilingue de diretoria secretario bilingue de gabinete secretario bilingue de presidencia secretario pleno bilingue secretario senior bilingue'),
  ('252315','Secretária trilíngüe','2523','Secretárias(os) executivas(os) e afins','secretaria trilingue secretarias os executivas os e afins assessor trilingue assistente trilingue auxiliar administrativo trilingue secretario pleno trilingue secretario senior trilingue secretario trilingue de diretoria secretario trilingue de gabinete secretario trilingue de presidencia'),
  ('252320','Tecnólogo em secretariado escolar','2523','Secretárias(os) executivas(os) e afins','tecnologo em secretariado escolar secretarias os executivas os e afins secretario de escola tecnologo secretario escolar tecnologo'),
  ('252405','Analista de recursos humanos','2524','Profissionais de recursos humanos','analista de recursos humanos profissionais de recursos humanos analista de cargos e salarios analista de ocupacoes'),
  ('252505','Administrador de fundos e carteiras de investimento','2525','Profissionais de administração ecônomico-financeira','administrador de fundos e carteiras de investimento profissionais de administracao economico financeira'),
  ('252510','Analista de câmbio','2525','Profissionais de administração ecônomico-financeira','analista de cambio profissionais de administracao economico financeira'),
  ('252515','Analista de cobrança (instituições financeiras)','2525','Profissionais de administração ecônomico-financeira','analista de cobranca instituicoes financeiras profissionais de administracao economico financeira'),
  ('252525','Analista de crédito (instituições financeiras)','2525','Profissionais de administração ecônomico-financeira','analista de credito instituicoes financeiras profissionais de administracao economico financeira'),
  ('252530','Analista de crédito rural','2525','Profissionais de administração ecônomico-financeira','analista de credito rural profissionais de administracao economico financeira'),
  ('252535','Analista de leasing','2525','Profissionais de administração ecônomico-financeira','analista de leasing profissionais de administracao economico financeira');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('252545','Analista financeiro (instituições financeiras)','2525','Profissionais de administração ecônomico-financeira','analista financeiro instituicoes financeiras profissionais de administracao economico financeira analista de planejamento financeiro'),
  ('252550','Profissional de relações com investidores','2525','Profissionais de administração ecônomico-financeira','profissional de relacoes com investidores profissionais de administracao economico financeira profissional de relacoes com o mercado profissional de ri relacoes com investidores'),
  ('252605','Gestor em segurança','2526','Profissionais da administração dos serviços de segurança','gestor em seguranca profissionais da administracao dos servicos de seguranca gerente de seguranca empresarial tecnologo em gestao de seguranca empresarial tecnologo em gestao de seguranca privada'),
  ('252705','Analista de pcp (programação e controle da produção)','2527','Profissionais de planejamento, programação e controles logisticos','analista de pcp programacao e controle da producao profissionais de planejamento programacao e controles logisticos'),
  ('252710','Analista de planejamento de materias','2527','Profissionais de planejamento, programação e controles logisticos','analista de planejamento de materias profissionais de planejamento programacao e controles logisticos'),
  ('252715','Analista de logistica','2527','Profissionais de planejamento, programação e controles logisticos','analista de logistica profissionais de planejamento programacao e controles logisticos'),
  ('252720','Analista de projetos logisticos','2527','Profissionais de planejamento, programação e controles logisticos','analista de projetos logisticos profissionais de planejamento programacao e controles logisticos'),
  ('252725','Analista de gestão de estoque','2527','Profissionais de planejamento, programação e controles logisticos','analista de gestao de estoque profissionais de planejamento programacao e controles logisticos analista de estoque analista de inventario'),
  ('253110','Redator de publicidade','2531','Profissionais de publicidade','redator de publicidade profissionais de publicidade'),
  ('253115','Publicitário','2531','Profissionais de publicidade','publicitario profissionais de publicidade');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('253120','Diretor de mídia (publicidade)','2531','Profissionais de publicidade','diretor de midia publicidade profissionais de publicidade coordenador de midia'),
  ('253125','Diretor de arte (publicidade)','2531','Profissionais de publicidade','diretor de arte publicidade profissionais de publicidade'),
  ('253130','Diretor de criação','2531','Profissionais de publicidade','diretor de criacao profissionais de publicidade'),
  ('253135','Diretor de contas (publicidade)','2531','Profissionais de publicidade','diretor de contas publicidade profissionais de publicidade'),
  ('253140','Agenciador de propaganda','2531','Profissionais de publicidade','agenciador de propaganda profissionais de publicidade agenciador de publicidade corretor de anuncios publicidade'),
  ('253305','Corretor de valores, ativos financeiros, mercadorias e derivativos','2533','Corretores de valores, ativos financeiros, mercadorias e derivativos','corretor de valores ativos financeiros mercadorias e derivativos corretores de valores ativos financeiros mercadorias e derivativos corretor de mercadorias corretor de mercadorias e futuros operador de mercadorias e derivativos operador de bolsa pregao operador de bolsa de mercadorias e futuros operador de cambio comercio exterior operador de carteiras internacionais operador de mesa bolsa de valores operador de renda fixa operador de renda variavel operador financeiro'),
  ('253405','Analista de mídias sociais','2534','Profissionais de mídias digitais e afins','analista de midias sociais profissionais de midias digitais e afins analista de midias digitais analista de redes sociais assistente de midias sociais social media'),
  ('253410','Influenciador digital','2534','Profissionais de mídias digitais e afins','influenciador digital profissionais de midias digitais e afins criador de conteudo digital gerador de conteudo digital influencer produtor de conteudo digital'),
  ('254105','Auditor-fiscal da receita federal','2541','Auditores fiscais e técnicos da receita federal','auditor fiscal da receita federal auditores fiscais e tecnicos da receita federal'),
  ('254110','Técnico da receita federal','2541','Auditores fiscais e técnicos da receita federal','tecnico da receita federal auditores fiscais e tecnicos da receita federal');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('254205','Auditor-fiscal da previdência social','2542','Auditores fiscais da previdência social','auditor fiscal da previdencia social auditores fiscais da previdencia social'),
  ('254305','Auditor-fiscal do trabalho','2543','Auditores fiscais do trabalho','auditor fiscal do trabalho auditores fiscais do trabalho'),
  ('254310','Agente de higiene e segurança','2543','Auditores fiscais do trabalho','agente de higiene e seguranca auditores fiscais do trabalho'),
  ('254405','Fiscal de tributos estadual','2544','Fiscais de tributos estaduais e municipais','fiscal de tributos estadual fiscais de tributos estaduais e municipais'),
  ('254410','Fiscal de tributos municipal','2544','Fiscais de tributos estaduais e municipais','fiscal de tributos municipal fiscais de tributos estaduais e municipais'),
  ('254415','Técnico de tributos estadual','2544','Fiscais de tributos estaduais e municipais','tecnico de tributos estadual fiscais de tributos estaduais e municipais'),
  ('254420','Técnico de tributos municipal','2544','Fiscais de tributos estaduais e municipais','tecnico de tributos municipal fiscais de tributos estaduais e municipais'),
  ('254505','Fiscal de atividades urbanas','2545','Profissionais da fiscalização de atividades urbanas','fiscal de atividades urbanas profissionais da fiscalizacao de atividades urbanas agente fiscal atividades urbanas agente vistor auditor de atividades urbanas auditor fiscal de atividades urbanas fiscal de atividades economicas fiscal de feiras livres fiscal de posturas fiscal integrado fiscal municipal fiscal urbano inspetor fiscal'),
  ('261110','Assessor de imprensa','2611','Profissionais do jornalismo','assessor de imprensa profissionais do jornalismo'),
  ('261115','Diretor de redação','2611','Profissionais do jornalismo','diretor de redacao profissionais do jornalismo diretor adjunto');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('261120','Editor','2611','Profissionais do jornalismo','editor profissionais do jornalismo editor assistente editor de area editor de arte editor de fotografia editor de imagem editor de radio editor de web editor executivo'),
  ('261125','Jornalista','2611','Profissionais do jornalismo','jornalista profissionais do jornalismo assistente de editorial colunista colunista de jornal correspondente de jornal correspondente de linguas estrangeiras cronista diarista em jornal diretor noticiarista editorialista jornalista exclusive empregador jornalista empregador radiojornalista roteirista de jornal roteirista na imprensa'),
  ('261130','Produtor de texto','2611','Profissionais do jornalismo','produtor de texto profissionais do jornalismo'),
  ('261135','Repórter (exclusive rádio e televisão)','2611','Profissionais do jornalismo','reporter exclusive radio e televisao profissionais do jornalismo reporter cinematografico reporter correspondente reporter de area reporter de web reporter especial'),
  ('261140','Revisor de texto','2611','Profissionais do jornalismo','revisor de texto profissionais do jornalismo'),
  ('261205','Bibliotecário','2612','Profissionais da informação','bibliotecario profissionais da informacao bibliografo biblioteconomista cientista de informacao consultor de informacao especialista de informacao gerente de informacao gestor de informacao'),
  ('261210','Documentalista','2612','Profissionais da informação','documentalista profissionais da informacao analista de documentacao especialista de documentacao gerente de documentacao supervisor de controle de processos documentais supervisor de controle documental tecnico de documentacao tecnico em suporte de documentacao'),
  ('261305','Arquivista','2613','Arquivistas e museólogos','arquivista arquivistas e museologos administrador de arquivos encarregado de servico de arquivo medico e estatistica especialista em documentacao arquivistica especialista em organizacao de arquivos gestor de documentos'),
  ('261310','Museólogo','2613','Arquivistas e museólogos','museologo arquivistas e museologos especialista em conservacao de acervos especialista em documentacao museologica especialista em educacao em museus especialista em museografia de exposicao'),
  ('261405','Filólogo','2614','Filólogos,tradutores ,intérpretes e afins','filologo filologos tradutores interpretes e afins critico textual filologo dicionarista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('261410','Intérprete','2614','Filólogos,tradutores ,intérpretes e afins','interprete filologos tradutores interpretes e afins interprete comercial interprete de comunicacao eletronica interprete de conferencia interprete simultaneo tradutor simultaneo'),
  ('261415','Lingüista','2614','Filólogos,tradutores ,intérpretes e afins','linguista filologos tradutores interpretes e afins lexicografo lexicologo linguista dicionarista terminografo terminologo vocabularista'),
  ('261420','Tradutor','2614','Filólogos,tradutores ,intérpretes e afins','tradutor filologos tradutores interpretes e afins tradutor de textos eletronicos tradutor de textos escritos tradutor publico juramentado'),
  ('261425','Intérprete de língua de sinais','2614','Filólogos,tradutores ,intérpretes e afins','interprete de lingua de sinais filologos tradutores interpretes e afins guia interprete interprete de libras interprete educacional tradutor de libras tradutor interprete de libras'),
  ('261430','Audiodescritor','2614','Filólogos,tradutores ,intérpretes e afins','audiodescritor filologos tradutores interpretes e afins'),
  ('261505','Autor-roteirista','2615','Profissionais da escrita','autor roteirista profissionais da escrita adaptador de obras para teatro cinema e televisao argumentista roteirista de historia em quadrinhos autor roteirista de cinema autor roteirista de radio autor roteirista de teatro autor roteirista de televisao autor roteirista multimidia dramaturgista'),
  ('261510','Crítico','2615','Profissionais da escrita','critico profissionais da escrita critico de artes plasticas critico de cinema critico de danca critico de jornal ombudsman critico de musica critico de radio critico de teatro critico de televisao critico literario'),
  ('261515','Escritor de ficção','2615','Profissionais da escrita','escritor de ficcao profissionais da escrita autor de ficcao contista cronista de ficcao dramaturgo ensaista de ficcao escritor de cordel escritor de folhetim escritor de historias em quadrinhos escritor de novela de radio escritor de novela de televisao escritor de obras educativas de ficcao fabulista folclorista de ficcao letrista musica libretista memorialista de ficcao novelista escritor prosador romancista'),
  ('261520','Escritor de não ficção','2615','Profissionais da escrita','escritor de nao ficcao profissionais da escrita biografo cronista de nao ficcao enciclopedista ensaista de nao ficcao escritor de obra didatica escritor de obras cientificas escritor de obras educativas de nao ficcao escritor de obras tecnicas folclorista de nao ficcao memorialista de nao ficcao'),
  ('261525','Poeta','2615','Profissionais da escrita','poeta profissionais da escrita letrista trovador');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('261530','Redator de textos técnicos','2615','Profissionais da escrita','redator de textos tecnicos profissionais da escrita glossarista redator de anais redator de jornal redator de manuais tecnicos redator de textos cientificos redator de textos comerciais'),
  ('261605','Editor de jornal','2616','Editores','editor de jornal editores'),
  ('261610','Editor de livro','2616','Editores','editor de livro editores'),
  ('261615','Editor de mídia eletrônica','2616','Editores','editor de midia eletronica editores'),
  ('261620','Editor de revista','2616','Editores','editor de revista editores'),
  ('261625','Editor de revista científica','2616','Editores','editor de revista cientifica editores'),
  ('261705','Âncora de mídias audiovisuais','2617','Locutores, comentaristas e repórteres de mídias audiovisuais','ancora de midias audiovisuais locutores comentaristas e reporteres de midias audiovisuais ancora de radio e tv apresentador de radio e televisao'),
  ('261710','Comentarista de mídias audiovisuais','2617','Locutores, comentaristas e repórteres de mídias audiovisuais','comentarista de midias audiovisuais locutores comentaristas e reporteres de midias audiovisuais comentarista cultural comentarista de esportes comentarista de jornal comentarista de moda comentarista de radio e tv comentarista economico comentarista esportivo comentarista politico'),
  ('261715','Locutor de mídias audiovisuais','2617','Locutores, comentaristas e repórteres de mídias audiovisuais','locutor de midias audiovisuais locutores comentaristas e reporteres de midias audiovisuais comunicador de midias audiovisuais comunicador de radio e televisao locutor anunciador locutor apresentador animador locutor comercial locutor de chamadas promocionais e institucionais locutor de noticias locutor de radio e tv locutor de telejornal locutor esportivo locutor noticiarista locutor publicitario locutor operador narrador esportivo'),
  ('261730','Repórter de mídias audiovisuais','2617','Locutores, comentaristas e repórteres de mídias audiovisuais','reporter de midias audiovisuais locutores comentaristas e reporteres de midias audiovisuais radio reporter reporter de radio reporter de radio e tv reporter de televisao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('261805','Fotógrafo','2618','Fotógrafos profissionais','fotografo fotografos profissionais fotografo cientifico fotografo de aerofotografia fotografo de arquitetura fotografo de foto submarina fotografo de sensoriamento remoto fotografo documentarista fotografo industrial'),
  ('261810','Fotógrafo publicitário','2618','Fotógrafos profissionais','fotografo publicitario fotografos profissionais'),
  ('261815','Fotógrafo retratista','2618','Fotógrafos profissionais','fotografo retratista fotografos profissionais fotografo social retratista'),
  ('261820','Repórter fotográfico','2618','Fotógrafos profissionais','reporter fotografico fotografos profissionais fotojornalista'),
  ('261905','Continuista','2619','Assistentes de direção (tv) e continuístas','continuista assistentes de direcao tv e continuistas'),
  ('261910','Assistente de direção (tv)','2619','Assistentes de direção (tv) e continuístas','assistente de direcao tv assistentes de direcao tv e continuistas'),
  ('262105','Produtor cultural','2621','Produtores artísticos e culturais','produtor cultural produtores artisticos e culturais empresario de espetaculo tecnologo em producao cultural'),
  ('262110','Produtor cinematográfico','2621','Produtores artísticos e culturais','produtor cinematografico produtores artisticos e culturais produtor de imagem cinema produtor de som cinema'),
  ('262115','Produtor de rádio','2621','Produtores artísticos e culturais','produtor de radio produtores artisticos e culturais produtor de som radio'),
  ('262120','Produtor de teatro','2621','Produtores artísticos e culturais','produtor de teatro produtores artisticos e culturais produtor de som teatro');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('262125','Produtor de televisão','2621','Produtores artísticos e culturais','produtor de televisao produtores artisticos e culturais produtor de imagem televisao produtor de programa produtor de som televisao'),
  ('262130','Tecnólogo em produção fonográfica','2621','Produtores artísticos e culturais','tecnologo em producao fonografica produtores artisticos e culturais tecnologo em producao de musica eletronica tecnologo em producao musical'),
  ('262135','Tecnólogo em produção audiovisual','2621','Produtores artísticos e culturais','tecnologo em producao audiovisual produtores artisticos e culturais tecnologo em producao audiovisual cinema e video tecnologo em producao audiovisual radio e tv tecnologo em producao multimidia'),
  ('262205','Diretor de cinema','2622','Diretores de espetáculos e afins','diretor de cinema diretores de espetaculos e afins assistente de direcao de cinema cineasta diretor cinematografico diretor de estudio cinematografico'),
  ('262210','Diretor de programas de rádio','2622','Diretores de espetáculos e afins','diretor de programas de radio diretores de espetaculos e afins'),
  ('262215','Diretor de programas de televisão','2622','Diretores de espetáculos e afins','diretor de programas de televisao diretores de espetaculos e afins assistente de direcao de teatro'),
  ('262220','Diretor teatral','2622','Diretores de espetáculos e afins','diretor teatral diretores de espetaculos e afins assistente de direcao diretor circense diretor de televisao encenador teatral ensaiador de teatro gerente de arte teatral'),
  ('262225','Diretor de programação','2622','Diretores de espetáculos e afins','diretor de programacao diretores de espetaculos e afins gerente de programacao'),
  ('262230','Diretor de produção','2622','Diretores de espetáculos e afins','diretor de producao diretores de espetaculos e afins'),
  ('262235','Diretor artistíco','2622','Diretores de espetáculos e afins','diretor artistico diretores de espetaculos e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('262310','Cenógrafo de cinema','2623','Cenógrafos','cenografo de cinema cenografos'),
  ('262315','Cenógrafo de eventos','2623','Cenógrafos','cenografo de eventos cenografos'),
  ('262320','Cenógrafo de teatro','2623','Cenógrafos','cenografo de teatro cenografos'),
  ('262325','Cenógrafo de tv','2623','Cenógrafos','cenografo de tv cenografos'),
  ('262330','Diretor de arte','2623','Cenógrafos','diretor de arte cenografos'),
  ('262405','Artista (artes visuais)','2624','Artistas visuais,desenhistas industriais e conservadores-restauradores de bens culturais','artista artes visuais artistas visuais desenhistas industriais e conservadores restauradores de bens culturais aquarelista artesao artista visual artista plastico caricaturista cartunista ceramista artes visuais chargista escultor grafiteiro artes visuais gravador artes visuais ilustrador artes visuais pintor artes visuais'),
  ('262415','Conservador-restaurador de bens  culturais','2624','Artistas visuais,desenhistas industriais e conservadores-restauradores de bens culturais','conservador restaurador de bens culturais artistas visuais desenhistas industriais e conservadores restauradores de bens culturais restaurador de obras de arte'),
  ('262505','Ator','2625','Atores','ator atores artista de cinema artista de radio artista de teatro artista de televisao artista dramatico ator bonequeiro ator de cinema ator de radio ator de teatro ator de televisao ator dramatico ator dublador coadjuvante artistico comediante contador de historia declamador figurante humorista mimico radio ator teleator teleatriz vedete'),
  ('262605','Compositor','2626','Músicos compositores, arranjadores, regentes e musicólogos','compositor musicos compositores arranjadores regentes e musicologos autor de musica compositor de musica'),
  ('262610','Músico arranjador','2626','Músicos compositores, arranjadores, regentes e musicólogos','musico arranjador musicos compositores arranjadores regentes e musicologos orquestrador');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('262615','Músico regente','2626','Músicos compositores, arranjadores, regentes e musicólogos','musico regente musicos compositores arranjadores regentes e musicologos auxiliar de maestro diretor regente de bateria diretor regente musical instrutor de banda instrutor de fanfarra maestro maestro correpetidor maestro de banda mestre de banda mestre de bateria regente assistente regente auxiliar regente de banda regente de coral regente de orquestra regente interno'),
  ('262620','Musicólogo','2626','Músicos compositores, arranjadores, regentes e musicólogos','musicologo musicos compositores arranjadores regentes e musicologos historiador em musica pesquisador em musica'),
  ('262705','Músico intérprete cantor','2627','Músicos intérpretes','musico interprete cantor musicos interpretes musico interprete cantor erudito musico interprete cantor popular'),
  ('262710','Músico intérprete instrumentista','2627','Músicos intérpretes','musico interprete instrumentista musicos interpretes musico interprete instrumentista classico musico interprete instrumentista erudito musico interprete instrumentista popular'),
  ('262805','Assistente de coreografia','2628','Artistas da dança (exceto dança tradicional e popular)','assistente de coreografia artistas da danca exceto danca tradicional e popular'),
  ('262810','Bailarino (exceto danças populares)','2628','Artistas da dança (exceto dança tradicional e popular)','bailarino exceto dancas populares artistas da danca exceto danca tradicional e popular bailarino criador bailarino interprete dancarino'),
  ('262815','Coreógrafo','2628','Artistas da dança (exceto dança tradicional e popular)','coreografo artistas da danca exceto danca tradicional e popular bailarino coreografo coreografo bailarino'),
  ('262820','Dramaturgo de dança','2628','Artistas da dança (exceto dança tradicional e popular)','dramaturgo de danca artistas da danca exceto danca tradicional e popular'),
  ('262825','Ensaiador de dança','2628','Artistas da dança (exceto dança tradicional e popular)','ensaiador de danca artistas da danca exceto danca tradicional e popular'),
  ('262830','Professor de dança','2628','Artistas da dança (exceto dança tradicional e popular)','professor de danca artistas da danca exceto danca tradicional e popular maitre de ballet');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('262905','Decorador de interiores de nível superior','2629','Designer de interiores de nível superior','decorador de interiores de nivel superior designer de interiores de nivel superior ambientador decorador de interiores designers de ambientes designers de interiores planejador de interiores'),
  ('263105','Ministro de culto religioso','2631','Ministros de culto, missionários, teólogos e profissionais assemelhados','ministro de culto religioso ministros de culto missionarios teologos e profissionais assemelhados abade abadessa administrador apostolico administrador paroquial agaipi agbagigan agente de pastoral agonjai alabe alapini alayan anciao apostolo arcebispo arcipreste axogum baba de umbanda babakekere babalawo babalorixa babalossain babaoje bikkhu bikkuni bispo bispo auxiliar bispo coadjutor bispo emerito cambono capelao cardeal catequista clerigo conega conego confessor cura curimbeiro daboce dada voduno daia daiosho dere diacono diacono permanente dirigente espiritual de umbanda dom done dote egbonmi ekedi episcopiza evangelista frade frei freira gaiaku gato gheshe humbono hunjai hunto instrutor de curimba instrutor leigo de meditacao budista irma irmao iyakekere iyalorixa iyamoro iyawo izadioncoe kambondo poko kantoku diretor de missao kunha karai kyoshi mestre lama budista tibetano madre superiora madrinha de umbanda mameto ndenge mameto nkisi mejito meoncia metropolita ministro da eucaristia ministro das ezequias monge monge budista monge oficial responsavel por templo budista jushoku monsenhor mosoyoyo muezin muzenza nhanderu arandu nisosan noche novico oboosan olorixa osho padre padrinho de umbanda page paroco pastor evangelico pegigan pontifice pope prelado presbitero primaz prior prioressa rabino reitor religiosa religioso leigo reverendo rimban reitor de templo provincial roshi sacerdote sacerdotisa seminarista sheikh socho superior de missao sokan superintendente de culto religioso superior de culto religioso superior geral superiora de culto religioso swami tata kisaba tata nkisi tateto ndenge testemunha qualificada do matrimonio toy hunji toy vodunnon upasaka upasika vigario voduno ministro de culto religioso vodunsi ministro de culto religioso vodunsi poncile ministro de culto religioso xeramoe ministro de culto religioso xondaria ministro de culto religioso xondaro ministro de culto religioso ywyraja ministro de culto religioso'),
  ('263110','Missionário','2631','Ministros de culto, missionários, teólogos e profissionais assemelhados','missionario ministros de culto missionarios teologos e profissionais assemelhados bikku bikkhuni jushoku kaikyoshi lama tibetano missionario leigo missionario religioso missionario sacerdote obreiro biblico pastor pastor evangelista socho swami missionario zenji missionario'),
  ('263115','Teólogo','2631','Ministros de culto, missionários, teólogos e profissionais assemelhados','teologo ministros de culto missionarios teologos e profissionais assemelhados agba alim bokono cadi consagrado conselheiro correicional eclesiastico conselheiro do tribunal eclesiastico especialista em historia da tradicao doutrina e textos sagrados exegeta ima juiz do tribunal eclesiastico leigo consagrado mufti oba teologa'),
  ('271105','Chefe de cozinha','2711','Chefes de cozinha e afins','chefe de cozinha chefes de cozinha e afins chef chefe de partida chefe executivo de cozinha encarregado de cozinha subchefe de cozinha supervisor de cozinha'),
  ('271110','Tecnólogo em gastronomia','2711','Chefes de cozinha e afins','tecnologo em gastronomia chefes de cozinha e afins gastrologo'),
  ('300105','Técnico em mecatrônica - automação da manufatura','3001','Técnicos em mecatrônica','tecnico em mecatronica automacao da manufatura tecnicos em mecatronica tecnico em automacao industrial tecnico em manutencao mecatronica'),
  ('300110','Técnico em mecatrônica - robótica','3001','Técnicos em mecatrônica','tecnico em mecatronica robotica tecnicos em mecatronica'),
  ('300305','Técnico em eletromecânica','3003','Técnicos em eletromecânica','tecnico em eletromecanica tecnicos em eletromecanica auxiliar tecnico de instalacoes eletromecanicas reparador de equipamentos eletricos e eletronicos'),
  ('301205','Técnico de apoio à bioengenharia','3012','Técnicos de apoio à bioengenharia','tecnico de apoio a bioengenharia tecnicos de apoio a bioengenharia');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('311105','Técnico químico','3111','Técnicos químicos','tecnico quimico tecnicos quimicos analista de laboratorio quimico analista de produtos quimicos analista de tratamento de agua analista quimico tecnico de analise quimica tecnico de ciencias quimicas tecnico de desenvolvimento de analise quimica tecnico de industria quimica tecnico de laboratorio exclusive analises clinicas tecnico de laboratorio de agua e esgotos tecnico de sistema de tratamento de agua tecnico quimico exclusive analises quimicas tecnico quimico industrial'),
  ('311110','Técnico de celulose e papel','3111','Técnicos químicos','tecnico de celulose e papel tecnicos quimicos'),
  ('311115','Técnico em curtimento','3111','Técnicos químicos','tecnico em curtimento tecnicos quimicos tecnico quimico em couro tecnico quimico em curtimento'),
  ('311205','Técnico em petroquímica','3112','Técnicos de produção de indústrias químicas, petroquímicas, refino de petróleo, gás e afins','tecnico em petroquimica tecnicos de producao de industrias quimicas petroquimicas refino de petroleo gas e afins tecnico de industria petroquimica tecnico de processamento industrial petroquimica tecnico de processo petroquimico tecnico de producao gas combustivel tecnico de producao petroquimica tecnico de sistemas industriais petroquimica tecnico em refinacao de petroleo tecnico petroquimico'),
  ('311305','Técnico em materiais, produtos cerâmicos e vidros','3113','Técnicos em materiais, produtos cerâmicos e vidros','tecnico em materiais produtos ceramicos e vidros tecnicos em materiais produtos ceramicos e vidros tecnico ceramista tecnico em ceramica tecnico em vidros'),
  ('311505','Técnico de controle de meio ambiente','3115','Técnicos em controle ambiental, utilidades e tratamento de efluentes','tecnico de controle de meio ambiente tecnicos em controle ambiental utilidades e tratamento de efluentes tecnico de gestao do meio ambiente tecnico de saneamento e controle ambiental'),
  ('311510','Técnico de meteorologia','3115','Técnicos em controle ambiental, utilidades e tratamento de efluentes','tecnico de meteorologia tecnicos em controle ambiental utilidades e tratamento de efluentes tecnico hidrometrista'),
  ('311515','Técnico de utilidade (produção e distribuição de vapor, gases, óleos, combustíveis, energia)','3115','Técnicos em controle ambiental, utilidades e tratamento de efluentes','tecnico de utilidade producao e distribuicao de vapor gases oleos combustiveis energia tecnicos em controle ambiental utilidades e tratamento de efluentes auxiliar tecnico de centro de operacao do sistema de energia auxiliar tecnico de distribuicao de energia auxiliar tecnico de geracao de energia laboratorista de agua e controle ambiental tecnico de abastecimento captacao e distribuicao de agua tecnico de avaliacao de capacidade de estacao de tratamento e distribuicao de agua e esgoto tecnico de central termica'),
  ('311520','Técnico em tratamento de efluentes','3115','Técnicos em controle ambiental, utilidades e tratamento de efluentes','tecnico em tratamento de efluentes tecnicos em controle ambiental utilidades e tratamento de efluentes analista de estacao de tratamento de efluentes'),
  ('311605','Técnico têxtil','3116','Técnicos têxteis','tecnico textil tecnicos texteis');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('311610','Técnico têxtil (tratamentos químicos)','3116','Técnicos têxteis','tecnico textil tratamentos quimicos tecnicos texteis tecnico textil beneficiamento'),
  ('311615','Técnico têxtil de fiação','3116','Técnicos têxteis','tecnico textil de fiacao tecnicos texteis tecnico de fiacao'),
  ('311620','Técnico têxtil de malharia','3116','Técnicos têxteis','tecnico textil de malharia tecnicos texteis'),
  ('311625','Técnico têxtil de tecelagem','3116','Técnicos têxteis','tecnico textil de tecelagem tecnicos texteis'),
  ('311705','Colorista de papel','3117','Coloristas','colorista de papel coloristas'),
  ('311710','Colorista têxtil','3117','Coloristas','colorista textil coloristas tingidor de fios tingidor de tecidos'),
  ('311715','Preparador de tintas','3117','Coloristas','preparador de tintas coloristas colorista cromista preparador de pastas na fabricacao de tintas'),
  ('311725','Tingidor de couros e peles','3117','Coloristas','tingidor de couros e peles coloristas alvejador de couros alvejador de sola brazidor de curtume colorista na industria do couro colorista de couro marroquineiro operador de maquina de alvejar couros pintor de couros e peles a mao pintor de couros e peles a pistola'),
  ('312105','Técnico de obras civis','3121','Técnicos em construção civil (edificações)','tecnico de obras civis tecnicos em construcao civil edificacoes assistente de engenharia construcao civil auxiliar tecnico de engenharia construcao civil fiscal de medicao obras civis inspetor de obras tecnico de analista de custos construcao civil tecnico de construcao civil tecnico de edificacoes tecnico de edificacoes estradas e saneamento tecnico de engenharia civil tecnico de manutencao de obras tecnico de obras tecnico de planejamento de obras tecnico em canteiro de obras de construcao civil tecnico em desenho de construcao civil tecnico em laboratorio e campo de construcao civil tecnico orcamentista de obras na construcao civil'),
  ('312205','Técnico de estradas','3122','Técnicos em construção civil (obras de infraestrutura)','tecnico de estradas tecnicos em construcao civil obras de infraestrutura assistente tecnico de engenharia obras de infra estrutura de estrada auxiliar tecnico de conservacao de estradas caminhos e pontes auxiliar tecnico em obras de infra estrutura de estradas tecnico de construcao de estradas tecnico de inspecao e especificacao de materiais e equipamentos de construcao de estradas tecnico de projetos e obras de infra estrutura de estradas tecnico de transporte ferroviario tecnico em construcao civil de obras de infra estrutura de estradas tecnico em planejamento de obras de infra estrutura de estradas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('312210','Técnico de saneamento','3122','Técnicos em construção civil (obras de infraestrutura)','tecnico de saneamento tecnicos em construcao civil obras de infraestrutura assistente tecnico de engenharia de obras de saneamento auxiliar tecnico de obras saneamento tecnico de inspecao e especificacao de materiais e equipamentos de obras de saneamento tecnico de redes de agua e esgoto tecnico em construcao civil obras de saneamento tecnico em hidrometria obras de saneamento tecnico em planejamento de obras de infra estrutura de saneamento tecnico em sondagem obras de saneamento'),
  ('312305','Técnico em agrimensura','3123','Técnicos em geomática','tecnico em agrimensura tecnicos em geomatica'),
  ('312310','Técnico em geodésia e cartografia','3123','Técnicos em geomática','tecnico em geodesia e cartografia tecnicos em geomatica'),
  ('312315','Técnico em hidrografia','3123','Técnicos em geomática','tecnico em hidrografia tecnicos em geomatica auxiliar tecnico de hidrografia hidrotecnico'),
  ('312320','Topógrafo','3123','Técnicos em geomática','topografo tecnicos em geomatica auxiliar de topografo greidista'),
  ('313105','Eletrotécnico','3131','Técnicos em eletricidade e eletrotécnica','eletrotecnico tecnicos em eletricidade e eletrotecnica auxiliar de eletrotecnico tecnico de ensaios eletricos tecnico de operacao eletrotecnica'),
  ('313110','Eletrotécnico (produção de energia)','3131','Técnicos em eletricidade e eletrotécnica','eletrotecnico producao de energia tecnicos em eletricidade e eletrotecnica projetista eletrico tecnico de comandos e controle tecnico de projeto eletrotecnico'),
  ('313120','Técnico de manutenção elétrica','3131','Técnicos em eletricidade e eletrotécnica','tecnico de manutencao eletrica tecnicos em eletricidade e eletrotecnica tecnico de manutencao industrial'),
  ('313125','Técnico de manutenção elétrica de máquina','3131','Técnicos em eletricidade e eletrotécnica','tecnico de manutencao eletrica de maquina tecnicos em eletricidade e eletrotecnica tecnico em ferramentas eletricas'),
  ('313130','Técnico eletricista','3131','Técnicos em eletricidade e eletrotécnica','tecnico eletricista tecnicos em eletricidade e eletrotecnica tecnico de eletricidade tecnico de equipamentos eletricos tecnico de projetos eletricos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('313205','Técnico de manutenção eletrônica','3132','Técnicos em eletrônica','tecnico de manutencao eletronica tecnicos em eletronica eletronico de manutencao reparador tecnico tecnico de controle de processo de manutencao eletronica tecnico de manutencao de computador tecnico de producao eletronica tecnico eletronico de processo tecnico instrumentista'),
  ('313210','Técnico de manutenção eletrônica (circuitos de máquinas com comando numérico)','3132','Técnicos em eletrônica','tecnico de manutencao eletronica circuitos de maquinas com comando numerico tecnicos em eletronica tecnico eletronico de manutencao industrial'),
  ('313215','Técnico eletrônico','3132','Técnicos em eletrônica','tecnico eletronico tecnicos em eletronica auxiliar de eletronica auxiliar de tecnico de eletronica auxiliar tecnico eletronico eletronico de radio e televisao laboratorista de ensaios eletronicos tecnico de balancas eletronicas tecnico de industria eletronica tecnico de laboratorio de eletronica de automacao tecnico de radio e televisao tecnico de sistema automacao industrial tecnico eletronico em geral'),
  ('313220','Técnico em manutenção de equipamentos de informática','3132','Técnicos em eletrônica','tecnico em manutencao de equipamentos de informatica tecnicos em eletronica'),
  ('313305','Técnico de comunicação de dados','3133','Técnicos em telecomunicações','tecnico de comunicacao de dados tecnicos em telecomunicacoes tecnico de teleprocessamento'),
  ('313310','Técnico de rede (telecomunicações)','3133','Técnicos em telecomunicações','tecnico de rede telecomunicacoes tecnicos em telecomunicacoes'),
  ('313315','Técnico de telecomunicações (telefonia)','3133','Técnicos em telecomunicações','tecnico de telecomunicacoes telefonia tecnicos em telecomunicacoes analisador de trafego telefonico inspetor de centrais privadas de comutacao telefonica tecnico de comutacao telefonica tecnico de manipulacao de trafego telefonico tecnico de manutencao de equipamento de comutacao telefonica tecnico de operacoes de telecomunicacoes tecnico de telefonia'),
  ('313320','Técnico de transmissão (telecomunicações)','3133','Técnicos em telecomunicações','tecnico de transmissao telecomunicacoes tecnicos em telecomunicacoes tecnico de manutencao de equipamento de transmissao'),
  ('313405','Técnico em calibração','3134','Técnicos em calibração e instrumentação','tecnico em calibracao tecnicos em calibracao e instrumentacao'),
  ('313410','Técnico em instrumentação','3134','Técnicos em calibração e instrumentação','tecnico em instrumentacao tecnicos em calibracao e instrumentacao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('313415','Encarregado de manutenção de instrumentos de controle, medição e similares','3134','Técnicos em calibração e instrumentação','encarregado de manutencao de instrumentos de controle medicao e similares tecnicos em calibracao e instrumentacao'),
  ('313505','Técnico em fotônica','3135','Técnicos em fotônica','tecnico em fotonica tecnicos em fotonica tecnico em equipamentos opticos tecnico em fibras opticas tecnico em instalacao de sistemas opticos tecnico em laboratorio optico tecnico em laser tecnico em materiais opticos tecnico em medidas opticas tecnico em polimento de superficie optica'),
  ('314210','Técnico mecânico na manutenção de ferramentas','3142','Técnicos mecânicos (ferramentas)','tecnico mecanico na manutencao de ferramentas tecnicos mecanicos ferramentas especialista em ferramentas tecnico mecanico na manutencao de ferramentas planejador de processos manutencao de ferramentas tecnico em desenvolvimento de processos manutencao de ferramentas'),
  ('314305','Técnico em automobilística','3143','Técnicos em mecânica veicular','tecnico em automobilistica tecnicos em mecanica veicular tecnico automotivo'),
  ('314315','Técnico mecânico (embarcações)','3143','Técnicos em mecânica veicular','tecnico mecanico embarcacoes tecnicos em mecanica veicular tecnico mecanico naval tecnico naval'),
  ('314405','Técnico de manutenção de sistemas e instrumentos','3144','Técnicos mecânicos na manutenção de máquinas, sistemas e instrumentos','tecnico de manutencao de sistemas e instrumentos tecnicos mecanicos na manutencao de maquinas sistemas e instrumentos'),
  ('314410','Técnico em manutenção de máquinas','3144','Técnicos mecânicos na manutenção de máquinas, sistemas e instrumentos','tecnico em manutencao de maquinas tecnicos mecanicos na manutencao de maquinas sistemas e instrumentos'),
  ('314610','Técnico em caldeiraria','3146','Técnicos em metalurgia (estruturas metálicas)','tecnico em caldeiraria tecnicos em metalurgia estruturas metalicas tecnico de ensaios mecanicos caldeiraria tecnico de montagem caldeiraria tecnico de tubulacao caldeiraria'),
  ('314615','Técnico em estruturas metálicas','3146','Técnicos em metalurgia (estruturas metálicas)','tecnico em estruturas metalicas tecnicos em metalurgia estruturas metalicas inspetor dimensional estruturas metalicas tecnico de planejamento da industria metalurgica estruturas metalicas'),
  ('314620','Técnico em soldagem','3146','Técnicos em metalurgia (estruturas metálicas)','tecnico em soldagem tecnicos em metalurgia estruturas metalicas laboratorista metalografico soldagem metalografo tecnico tecnico de inspecao da industria metalurgica tecnico de planejamento da industria metalurgica soldagem tecnico de tratamento termico metalurgia tecnico em metalurgia soldagem');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('314625','Tecnólogo em soldagem','3146','Técnicos em metalurgia (estruturas metálicas)','tecnologo em soldagem tecnicos em metalurgia estruturas metalicas'),
  ('314705','Técnico de acabamento em siderurgia','3147','Técnicos em siderurgia','tecnico de acabamento em siderurgia tecnicos em siderurgia tecnico de linhas de acabamento em siderurgia'),
  ('314710','Técnico de aciaria em siderurgia','3147','Técnicos em siderurgia','tecnico de aciaria em siderurgia tecnicos em siderurgia tecnico de alto forno em siderurgia tecnico de controle de lingoteira tecnico de convertedor de aciaria em siderurgia tecnico de lingotamento'),
  ('314715','Técnico de fundição em siderurgia','3147','Técnicos em siderurgia','tecnico de fundicao em siderurgia tecnicos em siderurgia assistente tecnico de fundicao em siderurgia auxiliar tecnico de fundicao em siderurgia projetista de fundicao em siderurgia'),
  ('314720','Técnico de laminação em siderurgia','3147','Técnicos em siderurgia','tecnico de laminacao em siderurgia tecnicos em siderurgia'),
  ('314725','Técnico de redução na siderurgia (primeira fusão)','3147','Técnicos em siderurgia','tecnico de reducao na siderurgia primeira fusao tecnicos em siderurgia'),
  ('314730','Técnico de refratário em siderurgia','3147','Técnicos em siderurgia','tecnico de refratario em siderurgia tecnicos em siderurgia'),
  ('314805','Inspetor de equipamentos','3148','Especialistas em inspeções industriais','inspetor de equipamentos especialistas em inspecoes industriais inspetor de equipamentos estruturas metalicas inspetor dimensional estruturas metalicas'),
  ('314815','Inspetor de ensaios não destrutivos','3148','Especialistas em inspeções industriais','inspetor de ensaios nao destrutivos especialistas em inspecoes industriais inspetor de ensaios nao destrutivos correntes parasitas inspetor de ensaios nao destrutivos emissao acustica inspetor de ensaios nao destrutivos estanqueidade inspetor de ensaios nao destrutivos liquido penetrante inspetor de ensaios nao destrutivos particula magnetica inspetor de ensaios nao destrutivos radiografico inspetor de ensaios nao destrutivos termografia inspetor de ensaios nao destrutivos teste por pontos inspetor de ensaios nao destrutivos ultrassom inspetor de ensaios nao destrutivos visual'),
  ('314825','Inspetor de dutos','3148','Especialistas em inspeções industriais','inspetor de dutos especialistas em inspecoes industriais inspetor de dutos terrestres');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('314830','Inspetor de controle dimensional','3148','Especialistas em inspeções industriais','inspetor de controle dimensional especialistas em inspecoes industriais inspetor de controle dimensional caldeiraria e tubulacao inspetor de controle dimensional mecanica inspetor de controle dimensional montagem de maquinas inspetor de controle dimensional topografia'),
  ('314835','Inspetor de pintura','3148','Especialistas em inspeções industriais','inspetor de pintura especialistas em inspecoes industriais'),
  ('314840','Inspetor de manutenção','3148','Especialistas em inspeções industriais','inspetor de manutencao especialistas em inspecoes industriais inspetor de manutencao eletrica e instrumentacao inspetor de manutencao mecanica'),
  ('314845','Inspetor de soldagem','3148','Especialistas em inspeções industriais','inspetor de soldagem especialistas em inspecoes industriais'),
  ('316105','Técnico em geofísica','3161','Técnicos em geologia','tecnico em geofisica tecnicos em geologia'),
  ('316110','Técnico em geologia','3161','Técnicos em geologia','tecnico em geologia tecnicos em geologia tecnico de metalografia e petrografia tecnico de mineracao pesquisa geologica tecnico de pesquisa mineral'),
  ('316115','Técnico em geoquímica','3161','Técnicos em geologia','tecnico em geoquimica tecnicos em geologia'),
  ('316120','Técnico em geotecnia','3161','Técnicos em geologia','tecnico em geotecnia tecnicos em geologia'),
  ('317105','Desenvolvedor web (técnico)','3171','Técnicos de desenvolvimento de sistemas e aplicações','desenvolvedor web tecnico tecnicos de desenvolvimento de sistemas e aplicacoes desenvolvedor de internet tecnico desenvolvedor de plataforma web tecnico programador de internet'),
  ('317110','Desenvolvedor de sistemas de tecnologia da informação (técnico)','3171','Técnicos de desenvolvimento de sistemas e aplicações','desenvolvedor de sistemas de tecnologia da informacao tecnico tecnicos de desenvolvimento de sistemas e aplicacoes desenvolvedor de sustentacao de ti tecnico programador de sistemas de computador programador de sistemas de informacao tecnico de desenvolvimento de sistemas ti tecnico de desenvolvimento de software tecnico em programacao de computador');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('317115','Programador de máquinas - ferramenta com comando numérico','3171','Técnicos de desenvolvimento de sistemas e aplicações','programador de maquinas ferramenta com comando numerico tecnicos de desenvolvimento de sistemas e aplicacoes'),
  ('317120','Desenvolvedor de multimídia','3171','Técnicos de desenvolvimento de sistemas e aplicações','desenvolvedor de multimidia tecnicos de desenvolvimento de sistemas e aplicacoes desenvolvedor de games desenvolvedor de jogos desenvolvedor de jogos para computador game designer programador de aplicativos educacionais e de entretenimento programador de comunicacao de sistemas programador de comunicacao visual e sonora de sistemas programador de multimidia'),
  ('317205','Operador de computador','3172','Técnicos de suporte e monitoração ao usuário de tecnologia da informação.','operador de computador tecnicos de suporte e monitoracao ao usuario de tecnologia da informacao operador de computador inclusive microcomputador operador de sistema de computador operador de sistemas computacionais em rede'),
  ('317210','Técnico de suporte ao usuário de tecnologia da informação','3172','Técnicos de suporte e monitoração ao usuário de tecnologia da informação.','tecnico de suporte ao usuario de tecnologia da informacao tecnicos de suporte e monitoracao ao usuario de tecnologia da informacao analista de service desk assistente de service desk tecnico de apoio ao usuario de informatica helpdesk tecnico de suporte de ti'),
  ('318005','Desenhista técnico','3180','Desenhistas técnicos, em geral','desenhista tecnico desenhistas tecnicos em geral desenhista tecnico auxiliar'),
  ('318010','Desenhista copista','3180','Desenhistas técnicos, em geral','desenhista copista desenhistas tecnicos em geral copista de croqui desenhista copista cad operador de cad copista'),
  ('318015','Desenhista detalhista','3180','Desenhistas técnicos, em geral','desenhista detalhista desenhistas tecnicos em geral desenhista detalhista cad desenhista tecnico detalhista detalhista em desenho tecnico'),
  ('318105','Desenhista técnico (arquitetura)','3181','Desenhistas técnicos da construção civil e arquitetura','desenhista tecnico arquitetura desenhistas tecnicos da construcao civil e arquitetura cadista desenhista tecnico de arquitetura desenhista copista arquitetura desenhista de arquitetura'),
  ('318110','Desenhista técnico (cartografia)','3181','Desenhistas técnicos da construção civil e arquitetura','desenhista tecnico cartografia desenhistas tecnicos da construcao civil e arquitetura desenhista de cartografia desenhista tecnico de topografia'),
  ('318115','Desenhista técnico (construção civil)','3181','Desenhistas técnicos da construção civil e arquitetura','desenhista tecnico construcao civil desenhistas tecnicos da construcao civil e arquitetura desenhista de estrutura metalica construcao civil desenhista tecnico de engenharia civil');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('318120','Desenhista técnico (instalações hidrossanitárias)','3181','Desenhistas técnicos da construção civil e arquitetura','desenhista tecnico instalacoes hidrossanitarias desenhistas tecnicos da construcao civil e arquitetura desenhista de instalacoes de combate a incendio desenhista de instalacoes hidraulicas desenhista tecnico de hidraulica'),
  ('318205','Desenhista técnico mecânico','3182','Desenhistas técnicos da mecânica','desenhista tecnico mecanico desenhistas tecnicos da mecanica desenhista de carrocerias desenhista de estruturas metalicas mecanica desenhista de ferramentas mecanica desenhista de instalacoes mecanicas desenhista de tubulacao mecanica desenhista mecanico desenhista tecnico de ferramentas desenhista tecnico de maquinas desenhista tecnico de tubulacao'),
  ('318210','Desenhista técnico aeronáutico','3182','Desenhistas técnicos da mecânica','desenhista tecnico aeronautico desenhistas tecnicos da mecanica desenhista tecnico de aeronaves'),
  ('318305','Desenhista técnico (eletricidade e eletrônica)','3183','Desenhistas técnicos em eletricidade, eletrônica, eletromecânica, calefação, ventilação e refrigeração','desenhista tecnico eletricidade e eletronica desenhistas tecnicos em eletricidade eletronica eletromecanica calefacao ventilacao e refrigeracao desenhista de leiaute de circuito impresso desenhista tecnico eletromecanica desenhista tecnico em eletricidade desenhista tecnico em eletroeletronica desenhista tecnico em eletronica'),
  ('318310','Desenhista técnico (calefação, ventilação e refrigeração)','3183','Desenhistas técnicos em eletricidade, eletrônica, eletromecânica, calefação, ventilação e refrigeração','desenhista tecnico calefacao ventilacao e refrigeracao desenhistas tecnicos em eletricidade eletronica eletromecanica calefacao ventilacao e refrigeracao desenhista tecnico em calefacao desenhista tecnico em refrigeracao desenhista tecnico em ventilacao'),
  ('318405','Desenhista técnico (artes gráficas)','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico artes graficas desenhistas tecnicos de produtos e servicos diversos arte finalista desenhista tecnico de artes graficas desenhista tecnico de arte final'),
  ('318410','Desenhista técnico (ilustrações artísticas)','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico ilustracoes artisticas desenhistas tecnicos de produtos e servicos diversos desenhista de desenho animado desenhista de filatelia selos'),
  ('318415','Desenhista técnico (ilustrações técnicas)','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico ilustracoes tecnicas desenhistas tecnicos de produtos e servicos diversos desenhista letrista'),
  ('318420','Desenhista técnico (indústria têxtil)','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico industria textil desenhistas tecnicos de produtos e servicos diversos desenhista de fotoestamparia desenhista textil'),
  ('318425','Desenhista técnico (mobiliário)','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico mobiliario desenhistas tecnicos de produtos e servicos diversos desenhista de moveis');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('318430','Desenhista técnico de embalagens, maquetes e leiautes','3184','Desenhistas técnicos de produtos e serviços diversos','desenhista tecnico de embalagens maquetes e leiautes desenhistas tecnicos de produtos e servicos diversos desenhista de embalagens desenhista de leiautes desenhista maquetista'),
  ('318505','Desenhista projetista de arquitetura','3185','Desenhistas projetistas de construção civil e arquitetura','desenhista projetista de arquitetura desenhistas projetistas de construcao civil e arquitetura auxiliar de arquitetura desenhista calculista desenhista detalhista na arquitetura projetista na arquitetura'),
  ('318510','Desenhista projetista de construção civil','3185','Desenhistas projetistas de construção civil e arquitetura','desenhista projetista de construcao civil desenhistas projetistas de construcao civil e arquitetura auxiliar de engenheiro da construcao civil desenhista calculista na construcao civil desenhista detalhista na construcao civil projetista na construcao civil'),
  ('318605','Desenhista projetista de máquinas','3186','Desenhistas projetistas da mecânica','desenhista projetista de maquinas desenhistas projetistas da mecanica'),
  ('318610','Desenhista projetista mecânico','3186','Desenhistas projetistas da mecânica','desenhista projetista mecanico desenhistas projetistas da mecanica desenhista projetista de ferramentas desenhista projetista de moldes desenhista projetista de produtos mecanica projetista de ferramentas projetista de matrizes projetista de moldes'),
  ('318705','Desenhista projetista de eletricidade','3187','Desenhistas projetistas da eletrônica','desenhista projetista de eletricidade desenhistas projetistas da eletronica desenhista projetista eletroeletronico projetista de eletricidade projetista de instalacoes eletricas projetista de instrumentos eletricos projetista eletroeletronico projetista eletrotecnico'),
  ('318710','Desenhista projetista eletrônico','3187','Desenhistas projetistas da eletrônica','desenhista projetista eletronico desenhistas projetistas da eletronica desenhista projetista de circuitos impressos leiautista de circuitos impressos'),
  ('318805','Projetista de móveis','3188','Desenhistas projetistas e modelistas de produtos e serviços diversos','projetista de moveis desenhistas projetistas e modelistas de produtos e servicos diversos'),
  ('318810','Modelista de roupas','3188','Desenhistas projetistas e modelistas de produtos e serviços diversos','modelista de roupas desenhistas projetistas e modelistas de produtos e servicos diversos moldador de roupas'),
  ('318815','Modelista de calçados','3188','Desenhistas projetistas e modelistas de produtos e serviços diversos','modelista de calcados desenhistas projetistas e modelistas de produtos e servicos diversos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('319105','Técnico em calçados e artefatos de couro','3191','Técnicos do vestuário','tecnico em calcados e artefatos de couro tecnicos do vestuario'),
  ('319110','Técnico em confecções do vestuário','3191','Técnicos do vestuário','tecnico em confeccoes do vestuario tecnicos do vestuario'),
  ('319205','Técnico do mobiliário','3192','Técnicos do mobiliário e afins','tecnico do mobiliario tecnicos do mobiliario e afins tecnico em madeira e mobiliario tecnico em moveis e esquadrias tecnico em moveis fabricacao tecnico moveleiro'),
  ('320105','Técnico em bioterismo','3201','Técnicos em biologia','tecnico em bioterismo tecnicos em biologia tecnico de bioterio tecnico em criacao de animais de laboratorio'),
  ('320110','Técnico em histologia','3201','Técnicos em biologia','tecnico em histologia tecnicos em biologia'),
  ('321105','Técnico agrícola','3211','Técnicos agrícolas','tecnico agricola tecnicos agricolas agrotecnico tecnico agricola executor de operacoes aereas agricolas tecnico em agricultura tecnico em vitivinicultura'),
  ('321110','Técnico agropecuário','3211','Técnicos agrícolas','tecnico agropecuario tecnicos agricolas tecnico em agropecuaria tecnico em ovinocaprinocultura'),
  ('321205','Técnico em madeira','3212','Técnicos florestais','tecnico em madeira tecnicos florestais assistente tecnico em madeira tecnico madeireiro'),
  ('321210','Técnico florestal','3212','Técnicos florestais','tecnico florestal tecnicos florestais administrador florestal assistente tecnico florestal auxiliar tecnico florestal encarregado florestal tecnico ambiental tecnico de producao florestal tecnico de reflorestamento tecnico silvicultor'),
  ('321305','Técnico em piscicultura','3213','Técnicos em aqüicultura','tecnico em piscicultura tecnicos em aquicultura');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('321310','Técnico em carcinicultura','3213','Técnicos em aqüicultura','tecnico em carcinicultura tecnicos em aquicultura tecnico de camarao'),
  ('321315','Técnico em mitilicultura','3213','Técnicos em aqüicultura','tecnico em mitilicultura tecnicos em aquicultura tecnico em malococultura tecnico em mexilhoes tecnico em moluscos tecnico em ostras'),
  ('321320','Técnico em ranicultura','3213','Técnicos em aqüicultura','tecnico em ranicultura tecnicos em aquicultura'),
  ('322105','Técnico em acupuntura','3221','Tecnólogos e técnicos em terapias complementares e estéticas','tecnico em acupuntura tecnologos e tecnicos em terapias complementares e esteticas acupuntor acupunturista tecnico corporal em medicina tradicional chinesa'),
  ('322110','Podólogo','3221','Tecnólogos e técnicos em terapias complementares e estéticas','podologo tecnologos e tecnicos em terapias complementares e esteticas tecnico em podologia'),
  ('322115','Técnico em quiropraxia','3221','Tecnólogos e técnicos em terapias complementares e estéticas','tecnico em quiropraxia tecnologos e tecnicos em terapias complementares e esteticas'),
  ('322120','Massoterapeuta','3221','Tecnólogos e técnicos em terapias complementares e estéticas','massoterapeuta tecnologos e tecnicos em terapias complementares e esteticas massagista massoprevencionista'),
  ('322125','Terapeuta holístico','3221','Tecnólogos e técnicos em terapias complementares e estéticas','terapeuta holistico tecnologos e tecnicos em terapias complementares e esteticas homeopata nao medico naturopata terapeuta alternativo terapeuta naturalista'),
  ('322130','Esteticista','3221','Tecnólogos e técnicos em terapias complementares e estéticas','esteticista tecnologos e tecnicos em terapias complementares e esteticas esteticista corporal esteticista facial tecnico em estetica tecnologo em cosmetologia e estetica tecnologo em cosmetologia e estetica facial e corporal tecnologo em estetica tecnologo em estetica corporal facial e capilar tecnologo em estetica e cosmetica'),
  ('322135','Doula','3221','Tecnólogos e técnicos em terapias complementares e estéticas','doula tecnologos e tecnicos em terapias complementares e esteticas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('322140','Instrutor de pilates','3221','Tecnólogos e técnicos em terapias complementares e estéticas','instrutor de pilates tecnologos e tecnicos em terapias complementares e esteticas professor de pilates'),
  ('322205','Técnico de enfermagem','3222','Técnicos e auxiliares de enfermagem','tecnico de enfermagem tecnicos e auxiliares de enfermagem tecnico em hemotransfusao'),
  ('322210','Técnico de enfermagem de terapia intensiva','3222','Técnicos e auxiliares de enfermagem','tecnico de enfermagem de terapia intensiva tecnicos e auxiliares de enfermagem tecnico em hemodialise tecnico em uti'),
  ('322215','Técnico de enfermagem do trabalho','3222','Técnicos e auxiliares de enfermagem','tecnico de enfermagem do trabalho tecnicos e auxiliares de enfermagem tecnico de enfermagem em saude ocupacional tecnico de enfermagem ocupacional'),
  ('322220','Técnico de enfermagem psiquiátrica','3222','Técnicos e auxiliares de enfermagem','tecnico de enfermagem psiquiatrica tecnicos e auxiliares de enfermagem tecnico de enfermagem em saude mental'),
  ('322225','Instrumentador cirúrgico','3222','Técnicos e auxiliares de enfermagem','instrumentador cirurgico tecnicos e auxiliares de enfermagem instrumentador em cirurgia instrumentadora cirurgica'),
  ('322230','Auxiliar de enfermagem','3222','Técnicos e auxiliares de enfermagem','auxiliar de enfermagem tecnicos e auxiliares de enfermagem auxiliar de ambulatorio auxiliar de enfermagem de central de material esterelizado cme auxiliar de enfermagem de centro cirurgico auxiliar de enfermagem de clinica medica auxiliar de enfermagem de hospital auxiliar de enfermagem de saude publica auxiliar de enfermagem em hemodialise auxiliar de enfermagem em home care auxiliar de enfermagem em nefrologia auxiliar de enfermagem em saude mental auxiliar de ginecologia auxiliar de hipodermia auxiliar de obstetricia auxiliar de oftalmologia auxiliar de parteira auxiliar em hemotransfusao'),
  ('322235','Auxiliar de enfermagem do trabalho','3222','Técnicos e auxiliares de enfermagem','auxiliar de enfermagem do trabalho tecnicos e auxiliares de enfermagem auxiliar de enfermagem em saude ocupacional auxiliar de enfermagem ocupacional'),
  ('322240','Auxiliar de saúde (navegação marítima)','3222','Técnicos e auxiliares de enfermagem','auxiliar de saude navegacao maritima tecnicos e auxiliares de enfermagem auxiliar de saude maritimo'),
  ('322245','Técnico de enfermagem da estratégia de saúde da família','3222','Técnicos e auxiliares de enfermagem','tecnico de enfermagem da estrategia de saude da familia tecnicos e auxiliares de enfermagem');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('322250','Auxiliar de enfermagem da estratégia de saúde da família','3222','Técnicos e auxiliares de enfermagem','auxiliar de enfermagem da estrategia de saude da familia tecnicos e auxiliares de enfermagem'),
  ('322255','Técnico em agente comunitário de saúde','3222','Técnicos e auxiliares de enfermagem','tecnico em agente comunitario de saude tecnicos e auxiliares de enfermagem'),
  ('322305','Técnico em óptica e optometria','3223','Técnicos em óptica e optometria','tecnico em optica e optometria tecnicos em optica e optometria contatologo optico contatologo optico oftalmico optico optometrista optico protesista tecnico optometrista'),
  ('322405','Técnico em saúde bucal','3224','Técnicos de odontologia','tecnico em saude bucal tecnicos de odontologia'),
  ('322410','Protético dentário','3224','Técnicos de odontologia','protetico dentario tecnicos de odontologia'),
  ('322415','Auxiliar em saúde bucal','3224','Técnicos de odontologia','auxiliar em saude bucal tecnicos de odontologia atendente de clinica dentaria atendente de gabinete dentario atendente de servico odontologico atendente odontologico auxiliar de dentista'),
  ('322420','Auxiliar de prótese dentária','3224','Técnicos de odontologia','auxiliar de protese dentaria tecnicos de odontologia'),
  ('322425','Técnico em saúde bucal da estratégia de saúde da família','3224','Técnicos de odontologia','tecnico em saude bucal da estrategia de saude da familia tecnicos de odontologia'),
  ('322430','Auxiliar em saúde bucal da estratégia de saúde da família','3224','Técnicos de odontologia','auxiliar em saude bucal da estrategia de saude da familia tecnicos de odontologia'),
  ('322505','Técnico de ortopedia','3225','Técnicos em próteses ortopédicas','tecnico de ortopedia tecnicos em proteses ortopedicas ortesista protesista tecnico sapateiro ortopedico tecnico de aparelhos ortopedicos tecnico de oficina ortopedica tecnico de protese e ortese tecnico de protese ortopedica tecnico ortopedico');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('322605','Técnico de imobilização ortopédica','3226','Técnicos de imobilizações ortopédicas','tecnico de imobilizacao ortopedica tecnicos de imobilizacoes ortopedicas tecnico em aparelho gessado tecnico em gesso hospitalar tecnico em gesso ortopedico tecnico em imobilizacoes do aparelho locomotor tecnico em imobilizacoes gessadas tecnico engessador tecnico gessista'),
  ('323105','Técnico em pecuária','3231','Técnicos em pecuária','tecnico em pecuaria tecnicos em pecuaria tecnico em avicultura tecnico em zootecnia'),
  ('324105','Técnico em métodos eletrográficos em encefalografia','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnico em metodos eletrograficos em encefalografia tecnologos e tecnicos em metodos de diagnosticos e terapeutica operador de eletroencefalografo tecnico em captacoes bioeletricas do cerebro tecnico em eletroencefalografia tecnico em eletroencefalograma'),
  ('324110','Técnico em métodos gráficos em cardiologia','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnico em metodos graficos em cardiologia tecnologos e tecnicos em metodos de diagnosticos e terapeutica operador de eletrocardiografo tecnico em eletrocardiografia tecnico em eletrocardiograma tecnico em metodos eletrograficos em cardiologia tecnico em metodos nao invasivos em cardiologia'),
  ('324115','Técnico em radiologia e imagenologia','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnico em radiologia e imagenologia tecnologos e tecnicos em metodos de diagnosticos e terapeutica operador de raio x tecnico de radioterapia tecnico em hemodinamica tecnico em mamografia tecnico em medicina nuclear tecnico em radiologia tecnico em radiologia medica tecnico em radiologia odontologica tecnico em ressonancia magnetica tecnico em tomografia'),
  ('324120','Tecnólogo em radiologia','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnologo em radiologia tecnologos e tecnicos em metodos de diagnosticos e terapeutica'),
  ('324125','Tecnólogo oftálmico','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnologo oftalmico tecnologos e tecnicos em metodos de diagnosticos e terapeutica tecnologo em oftalmologia'),
  ('324130','Técnico em espirometria','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnico em espirometria tecnologos e tecnicos em metodos de diagnosticos e terapeutica tecnico em prova de funcao pulmonar'),
  ('324135','Técnico em polissonografia','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','tecnico em polissonografia tecnologos e tecnicos em metodos de diagnosticos e terapeutica tecnico do sono'),
  ('324140','Dosimetrista clínico','3241','Tecnólogos e técnicos em métodos de diagnósticos e terapêutica','dosimetrista clinico tecnologos e tecnicos em metodos de diagnosticos e terapeutica dosimetrista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('324205','Técnico em patologia clínica','3242','Técnicos de laboratórios de saúde e bancos de sangue','tecnico em patologia clinica tecnicos de laboratorios de saude e bancos de sangue tecnico de laboratorio de analises clinicas tecnico de laboratorio em patologia clinica tecnico de laboratorio medico tecnico em analises clinicas'),
  ('324215','Citotécnico','3242','Técnicos de laboratórios de saúde e bancos de sangue','citotecnico tecnicos de laboratorios de saude e bancos de sangue citotecnologista tecnico em citopatologia'),
  ('324220','Técnico em hemoterapia','3242','Técnicos de laboratórios de saúde e bancos de sangue','tecnico em hemoterapia tecnicos de laboratorios de saude e bancos de sangue tecnico em banco de sangue'),
  ('325005','Enólogo','3250','Enólogos, perfumistas e aromistas','enologo enologos perfumistas e aromistas enotecnico tecnico em enologia tecnologo em enologia tecnologo em viticultura e enologia'),
  ('325010','Aromista','3250','Enólogos, perfumistas e aromistas','aromista enologos perfumistas e aromistas flavorista tecnico em aromas'),
  ('325015','Perfumista','3250','Enólogos, perfumistas e aromistas','perfumista enologos perfumistas e aromistas criadores de perfumes'),
  ('325105','Auxiliar técnico em laboratório de farmácia','3251','Técnico em farmácia e em manipulação farmacêutica','auxiliar tecnico em laboratorio de farmacia tecnico em farmacia e em manipulacao farmaceutica auxiliar tecnico de manipulacao em laboratorio de farmacia'),
  ('325110','Técnico em laboratório de farmácia','3251','Técnico em farmácia e em manipulação farmacêutica','tecnico em laboratorio de farmacia tecnico em farmacia e em manipulacao farmaceutica manipulador em laboratorio de farmacia'),
  ('325115','Técnico em farmácia','3251','Técnico em farmácia e em manipulação farmacêutica','tecnico em farmacia tecnico em farmacia e em manipulacao farmaceutica'),
  ('325205','Técnico de alimentos','3252','Técnicos em produção, conservação  e de qualidade de alimentos','tecnico de alimentos tecnicos em producao conservacao e de qualidade de alimentos tecnico de bebidas tecnico de carnes e derivados tecnico de controle de qualidade de alimentos tecnico de frutas e hortalicas tecnico de graos e cereais tecnico de laticinios tecnico de massas alimenticias tecnico de panificacao tecnico de pescado e derivados tecnico de producao de alimentos tecnico em acucar e alcool tecnico em quimica de alimentos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('325210','Técnico em nutrição e dietética','3252','Técnicos em produção, conservação  e de qualidade de alimentos','tecnico em nutricao e dietetica tecnicos em producao conservacao e de qualidade de alimentos tecnico em nutricao'),
  ('325305','Técnico em biotecnologia','3253','Técnicos de apoio à biotecnologia','tecnico em biotecnologia tecnicos de apoio a biotecnologia'),
  ('325310','Técnico em imunobiológicos','3253','Técnicos de apoio à biotecnologia','tecnico em imunobiologicos tecnicos de apoio a biotecnologia'),
  ('328105','Embalsamador','3281','Técnicos em necrópsia e taxidermistas','embalsamador tecnicos em necropsia e taxidermistas'),
  ('328110','Taxidermista','3281','Técnicos em necrópsia e taxidermistas','taxidermista tecnicos em necropsia e taxidermistas'),
  ('331105','Professor de nível médio na educação infantil','3311','Professores de nível médio na educação infantil','professor de nivel medio na educacao infantil professores de nivel medio na educacao infantil educador infantil de nivel medio professor de escolinha maternal professor de jardim da infancia professor de maternal professor de pre escola'),
  ('331110','Auxiliar de desenvolvimento infantil','3311','Professores de nível médio na educação infantil','auxiliar de desenvolvimento infantil professores de nivel medio na educacao infantil atendente de creche auxiliar de creche crecheira'),
  ('331205','Professor de nível médio no ensino fundamental','3312','Professores de nível médio no ensino fundamental','professor de nivel medio no ensino fundamental professores de nivel medio no ensino fundamental professor de ensino fundamental series iniciais professor de ensino fundamental de primeira a quarta series professor de ensino fundamental nas quatro primeiras series professor i ensino fundamental'),
  ('331305','Professor de nível médio no ensino profissionalizante','3313','Professores de nível médio no ensino profissionalizante','professor de nivel medio no ensino profissionalizante professores de nivel medio no ensino profissionalizante docente de nivel medio no ensino profissionalizante instrutor de nivel medio no ensino profissionalizante monitor de nivel medio no ensino profissionalizante'),
  ('332105','Professor leigo no ensino fundamental','3321','Professores leigos no ensino fundamental','professor leigo no ensino fundamental professores leigos no ensino fundamental professor assistente de regencia de classe professor indigenista bilingue professor leigo em classe multisseriada professor leigo em regencia de classe professor leigo responsavel por escolas rurais professor nao habilitado no ensino fundamental professor sem formacao para o magisterio');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('332205','Professor prático no ensino profissionalizante','3322','Professores práticos no ensino profissionalizante','professor pratico no ensino profissionalizante professores praticos no ensino profissionalizante instrutor no ensino profissionalizante'),
  ('333105','Instrutor de auto-escola','3331','Instrutores e professores de cursos livres','instrutor de auto escola instrutores e professores de cursos livres'),
  ('333110','Instrutor de cursos livres','3331','Instrutores e professores de cursos livres','instrutor de cursos livres instrutores e professores de cursos livres instrutor de equitacao para equoterapia'),
  ('333115','Professores de cursos livres','3331','Instrutores e professores de cursos livres','professores de cursos livres instrutores e professores de cursos livres'),
  ('334105','Inspetor de alunos de escola privada','3341','Inspetores de alunos e afins','inspetor de alunos de escola privada inspetores de alunos e afins'),
  ('334110','Inspetor de alunos de escola pública','3341','Inspetores de alunos e afins','inspetor de alunos de escola publica inspetores de alunos e afins agente de organizacao escolar agente educador auxiliar tecnico de educacao bedel inspetor de alunos inspetor de disciplina monitor de alunos'),
  ('334115','Monitor de transporte escolar','3341','Inspetores de alunos e afins','monitor de transporte escolar inspetores de alunos e afins'),
  ('341105','Piloto comercial (exceto linhas aéreas)','3411','Pilotos de aviação comercial, mecânicos de vôo e afins','piloto comercial exceto linhas aereas pilotos de aviacao comercial mecanicos de voo e afins piloto comercial'),
  ('341110','Piloto comercial de helicóptero (exceto linhas aéreas)','3411','Pilotos de aviação comercial, mecânicos de vôo e afins','piloto comercial de helicoptero exceto linhas aereas pilotos de aviacao comercial mecanicos de voo e afins'),
  ('341115','Mecânico de vôo','3411','Pilotos de aviação comercial, mecânicos de vôo e afins','mecanico de voo pilotos de aviacao comercial mecanicos de voo e afins');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('341120','Piloto agrícola','3411','Pilotos de aviação comercial, mecânicos de vôo e afins','piloto agricola pilotos de aviacao comercial mecanicos de voo e afins'),
  ('341205','Contramestre de cabotagem','3412','Técnicos marítimos, fluviários e pescadores de convés','contramestre de cabotagem tecnicos maritimos fluviarios e pescadores de conves'),
  ('341210','Mestre de cabotagem','3412','Técnicos marítimos, fluviários e pescadores de convés','mestre de cabotagem tecnicos maritimos fluviarios e pescadores de conves capitao de pequena cabotagem mestre de pequena cabotagem'),
  ('341215','Mestre fluvial','3412','Técnicos marítimos, fluviários e pescadores de convés','mestre fluvial tecnicos maritimos fluviarios e pescadores de conves'),
  ('341220','Patrão de pesca de alto-mar','3412','Técnicos marítimos, fluviários e pescadores de convés','patrao de pesca de alto mar tecnicos maritimos fluviarios e pescadores de conves'),
  ('341225','Patrão de pesca na navegação interior','3412','Técnicos marítimos, fluviários e pescadores de convés','patrao de pesca na navegacao interior tecnicos maritimos fluviarios e pescadores de conves'),
  ('341230','Piloto fluvial','3412','Técnicos marítimos, fluviários e pescadores de convés','piloto fluvial tecnicos maritimos fluviarios e pescadores de conves'),
  ('341235','Técnico em sinalização náutica','3412','Técnicos marítimos, fluviários e pescadores de convés','tecnico em sinalizacao nautica tecnicos maritimos fluviarios e pescadores de conves agente de atuidade maritima e fluvial faroleiro meio militar'),
  ('341240','Técnicos em manobras em equipamentos de convés','3412','Técnicos marítimos, fluviários e pescadores de convés','tecnicos em manobras em equipamentos de conves tecnicos maritimos fluviarios e pescadores de conves manobras e reparos'),
  ('341245','Técnico em sinais navais','3412','Técnicos marítimos, fluviários e pescadores de convés','tecnico em sinais navais tecnicos maritimos fluviarios e pescadores de conves sinaleiro naval');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('341250','Auxiliar técnico de sinalização nautica','3412','Técnicos marítimos, fluviários e pescadores de convés','auxiliar tecnico de sinalizacao nautica tecnicos maritimos fluviarios e pescadores de conves auxiliar de faroleiro'),
  ('341305','Condutor maquinista motorista fluvial','3413','Técnicos marítimos e fluviários de máquinas','condutor maquinista motorista fluvial tecnicos maritimos e fluviarios de maquinas'),
  ('341310','Condutor de máquinas','3413','Técnicos marítimos e fluviários de máquinas','condutor de maquinas tecnicos maritimos e fluviarios de maquinas'),
  ('341315','Eletricista de bordo','3413','Técnicos marítimos e fluviários de máquinas','eletricista de bordo tecnicos maritimos e fluviarios de maquinas'),
  ('341320','Condutor de máquinas (bombeador)','3413','Técnicos marítimos e fluviários de máquinas','condutor de maquinas bombeador tecnicos maritimos e fluviarios de maquinas'),
  ('341325','Condutor de máquinas (mecânico)','3413','Técnicos marítimos e fluviários de máquinas','condutor de maquinas mecanico tecnicos maritimos e fluviarios de maquinas'),
  ('342105','Analista de transporte em comércio exterior','3421','Especialistas em logística de transportes','analista de transporte em comercio exterior especialistas em logistica de transportes agente de comercio exterior auxiliar de exportacao e importacao transitario de cargas'),
  ('342110','Operador de transporte multimodal','3421','Especialistas em logística de transportes','operador de transporte multimodal especialistas em logistica de transportes analista de transporte multimodal programador de transporte multimodal tecnico de operacao de transporte'),
  ('342115','Controlador de serviços de máquinas e veículos','3421','Especialistas em logística de transportes','controlador de servicos de maquinas e veiculos especialistas em logistica de transportes supervisor operacional dos servicos de maquinas e veiculos tecnico de operacoes de servicos de maquinas e veiculos'),
  ('342120','Afretador','3421','Especialistas em logística de transportes','afretador especialistas em logistica de transportes agenciador de cargas agente de carga agente de transporte corretor de frete');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('342125','Tecnólogo em logística de transporte','3421','Especialistas em logística de transportes','tecnologo em logistica de transporte especialistas em logistica de transportes analista de logistica de transporte assistente de logistica de transporte'),
  ('342205','Ajudante de despachante aduaneiro','3422','Despachantes aduaneiros','ajudante de despachante aduaneiro despachantes aduaneiros ajudante de despachante alfandegario'),
  ('342210','Despachante aduaneiro','3422','Despachantes aduaneiros','despachante aduaneiro despachantes aduaneiros despachante alfandegario'),
  ('342215','Analista de desembaraço aduaneiro','3422','Despachantes aduaneiros','analista de desembaraco aduaneiro despachantes aduaneiros assistente de desembaraco aduaneiro'),
  ('342305','Chefe de serviço de transporte rodoviário (passageiros e cargas)','3423','Técnicos em transportes rodoviários','chefe de servico de transporte rodoviario passageiros e cargas tecnicos em transportes rodoviarios assistente de trafego rodoviario chefe de departamento de motoristas chefe de servico de transporte rodoviario chefe de transporte no servico publico chefe de transportes exclusive no servico publico coordenador de trafego rodoviario encarregado de linha de transporte rodoviario encarregado de trafego rodoviario gerente de frota transporte rodoviario gerente de trafego rodoviario programador de transporte rodoviario supervisor de trafego rodoviario'),
  ('342310','Inspetor de serviços de transportes rodoviários (passageiros e cargas)','3423','Técnicos em transportes rodoviários','inspetor de servicos de transportes rodoviarios passageiros e cargas tecnicos em transportes rodoviarios agente rodoviario chefe de garagem transporte rodoviario controlador de servico de transporte rodoviario inspetor de carga e descarga inspetor de carregadoria de embarque rodoviario inspetor de trafego rodoviario inspetor de transporte rodoviario instrutor de motoristas'),
  ('342405','Agente de estação (ferrovia e metrô)','3424','Técnicos em transportes metroferroviários','agente de estacao ferrovia e metro tecnicos em transportes metroferroviarios agente de patio e terminais ferrovia e metro assistente de estacao metro e ferrovia chefe de estacao ferrovia supervisor de estacao metro e ferrovia supervisor geral de operacao metro'),
  ('342410','Operador de centro de controle (ferrovia e metrô)','3424','Técnicos em transportes metroferroviários','operador de centro de controle ferrovia e metro tecnicos em transportes metroferroviarios controlador de centro de controle operacional controlador de centro de controle operacional metro e ferrovia controlador de trafego operador de programacao ferrovia supervisor de centro de controle ferrovia e metro'),
  ('342505','Controlador de tráfego aéreo','3425','Técnicos em transportes aéreos','controlador de trafego aereo tecnicos em transportes aereos controlador de voo operador de torre de controle aereo profissional de trafego aereo'),
  ('342510','Despachante operacional de vôo','3425','Técnicos em transportes aéreos','despachante operacional de voo tecnicos em transportes aereos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('342515','Fiscal de aviação civil (fac)','3425','Técnicos em transportes aéreos','fiscal de aviacao civil fac tecnicos em transportes aereos'),
  ('342530','Inspetor de aviação civil','3425','Técnicos em transportes aéreos','inspetor de aviacao civil tecnicos em transportes aereos'),
  ('342535','Operador de atendimento aeroviário','3425','Técnicos em transportes aéreos','operador de atendimento aeroviario tecnicos em transportes aereos atendente de aeroporto'),
  ('342550','Agente de proteção de aviação civil','3425','Técnicos em transportes aéreos','agente de protecao de aviacao civil tecnicos em transportes aereos'),
  ('342555','Fiscal de pista de aeroporto','3425','Técnicos em transportes aéreos','fiscal de pista de aeroporto tecnicos em transportes aereos fiscal de patio aeroporto'),
  ('342560','Operador de rampa ( transporte aéreo)','3425','Técnicos em transportes aéreos','operador de rampa transporte aereo tecnicos em transportes aereos'),
  ('342605','Chefe de estação portuária','3426','Técnicos em transportes por vias navegáveis e operações portuárias','chefe de estacao portuaria tecnicos em transportes por vias navegaveis e operacoes portuarias agente de estacao portuaria'),
  ('351105','Técnico de contabilidade','3511','Técnicos em contabilidade','tecnico de contabilidade tecnicos em contabilidade'),
  ('351110','Chefe de contabilidade (técnico)','3511','Técnicos em contabilidade','chefe de contabilidade tecnico tecnicos em contabilidade'),
  ('351115','Consultor contábil (técnico)','3511','Técnicos em contabilidade','consultor contabil tecnico tecnicos em contabilidade');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('351305','Técnico em administração','3513','Técnicos em administração','tecnico em administracao tecnicos em administracao chefe de recurso de glosa de contas de convenios administracao de hospital chefe de recurso de glosas de contas nos hostpitais administracao de convenios e fonte pagadora'),
  ('351310','Técnico em administração de comércio exterior','3513','Técnicos em administração','tecnico em administracao de comercio exterior tecnicos em administracao'),
  ('351315','Agente de recrutamento e seleção','3513','Técnicos em administração','agente de recrutamento e selecao tecnicos em administracao'),
  ('351405','Escrevente','3514','Serventuários da justiça e afins','escrevente serventuarios da justica e afins escrevente extra judicial escrevente judicial oficial maior'),
  ('351410','Escrivão judicial','3514','Serventuários da justiça e afins','escrivao judicial serventuarios da justica e afins avaliador judicial escrivao depositario publico distribuidor publico escrivao civil escrivao criminal partidor judicial'),
  ('351415','Escrivão extra - judicial','3514','Serventuários da justiça e afins','escrivao extra judicial serventuarios da justica e afins escrivao de cartorio oficial de registro tabeliao da justica tabeliao substituto'),
  ('351420','Escrivão de polícia','3514','Serventuários da justiça e afins','escrivao de policia serventuarios da justica e afins'),
  ('351425','Oficial de justiça','3514','Serventuários da justiça e afins','oficial de justica serventuarios da justica e afins oficial judiciario oficial legislativo'),
  ('351430','Auxiliar de serviços jurídicos','3514','Serventuários da justiça e afins','auxiliar de servicos juridicos serventuarios da justica e afins auxiliar juridico'),
  ('351435','Mediador de conflitos','3514','Serventuários da justiça e afins','mediador de conflitos serventuarios da justica e afins mediador extrajudicial');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('351440','Árbitro extrajudicial','3514','Serventuários da justiça e afins','arbitro extrajudicial serventuarios da justica e afins'),
  ('351505','Técnico em secretariado','3515','Técnicos em secretariado, taquígrafos e estenotipistas','tecnico em secretariado tecnicos em secretariado taquigrafos e estenotipistas secretaria tecnico em secretariado portugues secretario tecnico de nivel medio secretario assistente administrativo tecnico tecnico em secretariado portugues'),
  ('351510','Taquígrafo','3515','Técnicos em secretariado, taquígrafos e estenotipistas','taquigrafo tecnicos em secretariado taquigrafos e estenotipistas estenografo taquigrafo em linguas estrangeiras taquigrafo judiciario taquigrafo parlamentar taquigrafo revisor'),
  ('351515','Estenotipista','3515','Técnicos em secretariado, taquígrafos e estenotipistas','estenotipista tecnicos em secretariado taquigrafos e estenotipistas escrevente tecnico estenotipista estenotipista em close caption estenotipista free lancer estenotipista tecnico judiciario estenotipista tecnico parlamentar'),
  ('351605','Técnico em segurança do trabalho','3516','Técnicos em segurança do trabalho','tecnico em seguranca do trabalho tecnicos em seguranca do trabalho supervisor de seguranca do trabalho tecnico em meio ambiente seguranca e saude tecnico em seguranca industrial'),
  ('351610','Técnico em higiene ocupacional','3516','Técnicos em segurança do trabalho','tecnico em higiene ocupacional tecnicos em seguranca do trabalho'),
  ('351705','Analista de seguros (técnico)','3517','Técnicos de seguros e afins','analista de seguros tecnico tecnicos de seguros e afins analista tecnico de seguros subscritor assistente de seguros'),
  ('351710','Analista de sinistros','3517','Técnicos de seguros e afins','analista de sinistros tecnicos de seguros e afins analista tecnico de sinistros tecnico de sinistros'),
  ('351715','Assistente comercial de seguros','3517','Técnicos de seguros e afins','assistente comercial de seguros tecnicos de seguros e afins assistente de contas de seguros assistente de negocios de seguros inspetor de producao de seguros'),
  ('351720','Assistente técnico de seguros','3517','Técnicos de seguros e afins','assistente tecnico de seguros tecnicos de seguros e afins assistente de analista de produtos assistente de produtos tecnico de seguros');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('351725','Inspetor de risco','3517','Técnicos de seguros e afins','inspetor de risco tecnicos de seguros e afins representante de controle de perdas vistoriador de risco de auto'),
  ('351730','Inspetor de sinistros','3517','Técnicos de seguros e afins','inspetor de sinistros tecnicos de seguros e afins comissario de avarias inspetor de avarias regulador de sinistros vistoriador de sinistros'),
  ('351735','Técnico de resseguros','3517','Técnicos de seguros e afins','tecnico de resseguros tecnicos de seguros e afins'),
  ('351740','Técnico de seguros','3517','Técnicos de seguros e afins','tecnico de seguros tecnicos de seguros e afins'),
  ('351805','Detetive profissional','3518','Agentes de investigação e identificação','detetive profissional agentes de investigacao e identificacao agente de investigacao privada detetive particular investigador particular'),
  ('351810','Investigador de polícia','3518','Agentes de investigação e identificação','investigador de policia agentes de investigacao e identificacao agente policial comissario de policia detetive de policia inspetor de policia'),
  ('351815','Papiloscopista policial','3518','Agentes de investigação e identificação','papiloscopista policial agentes de investigacao e identificacao datiloscopista perito em identificacao perito papiloscopista tecnico de identificacao papiloscopista'),
  ('351905','Agente de inteligência','3519','Técnicos da inteligência','agente de inteligencia tecnicos da inteligencia'),
  ('351910','Agente técnico de inteligência','3519','Técnicos da inteligência','agente tecnico de inteligencia tecnicos da inteligencia tecnico de suporte a inteligencia grupo apoio tecnico em inteligencia grupo informacoes'),
  ('352205','Agente de defesa ambiental','3522','Agentes da saúde e do meio ambiente','agente de defesa ambiental agentes da saude e do meio ambiente agente de defesa florestal agente de fiscalizacao ambiental agente de inspecao de pesca analista ambiental analistas de projetos ambientais fiscal do meio ambiente fiscal florestal guarda ambiental guarda florestal guarda parques inspetor agricola policia florestal e de mananciais');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('352210','Agente de saúde pública','3522','Agentes da saúde e do meio ambiente','agente de saude publica agentes da saude e do meio ambiente agente de saneamento agente sanitarista fiscal de higiene fiscal de obras inspetor de comercializacao de produtos inspetor de saneamento'),
  ('352305','Metrologista','3523','Agentes  fiscais metrológicos e de qualidade','metrologista agentes fiscais metrologicos e de qualidade inspetor de medicao metrologista auxiliar'),
  ('352310','Agente fiscal de qualidade','3523','Agentes  fiscais metrológicos e de qualidade','agente fiscal de qualidade agentes fiscais metrologicos e de qualidade fiscal de pesos e medidas inspetor de equipamentos inspetor de transporte de produtos perigosos inspetor tecnico de qualidade'),
  ('352315','Agente fiscal metrológico','3523','Agentes  fiscais metrológicos e de qualidade','agente fiscal metrologico agentes fiscais metrologicos e de qualidade'),
  ('352320','Agente fiscal têxtil','3523','Agentes  fiscais metrológicos e de qualidade','agente fiscal textil agentes fiscais metrologicos e de qualidade fiscal textil'),
  ('352405','Agente de direitos autorais','3524','Profissionais de direitos autorais e de avaliacão de produtos dos meios de comunicação','agente de direitos autorais profissionais de direitos autorais e de avaliacao de produtos dos meios de comunicacao'),
  ('352410','Avaliador de produtos dos meios de comunicação','3524','Profissionais de direitos autorais e de avaliacão de produtos dos meios de comunicação','avaliador de produtos dos meios de comunicacao profissionais de direitos autorais e de avaliacao de produtos dos meios de comunicacao'),
  ('352420','Técnico em direitos autorais','3524','Profissionais de direitos autorais e de avaliacão de produtos dos meios de comunicação','tecnico em direitos autorais profissionais de direitos autorais e de avaliacao de produtos dos meios de comunicacao'),
  ('354120','Agente de vendas de serviços','3541','Especialistas em promoção de produtos e vendas','agente de vendas de servicos especialistas em promocao de produtos e vendas vendedor de informacoes comerciais'),
  ('354125','Assistente de vendas','3541','Especialistas em promoção de produtos e vendas','assistente de vendas especialistas em promocao de produtos e vendas');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('354130','Promotor de vendas especializado','3541','Especialistas em promoção de produtos e vendas','promotor de vendas especializado especialistas em promocao de produtos e vendas'),
  ('354135','Técnico de vendas','3541','Especialistas em promoção de produtos e vendas','tecnico de vendas especialistas em promocao de produtos e vendas representante tecnico de vendas'),
  ('354140','Técnico em atendimento e vendas','3541','Especialistas em promoção de produtos e vendas','tecnico em atendimento e vendas especialistas em promocao de produtos e vendas'),
  ('354145','Vendedor pracista','3541','Especialistas em promoção de produtos e vendas','vendedor pracista especialistas em promocao de produtos e vendas'),
  ('354150','Propagandista de produtos famacêuticos','3541','Especialistas em promoção de produtos e vendas','propagandista de produtos famaceuticos especialistas em promocao de produtos e vendas consultor de produtos farmaceuticos representante de produtos farmaceuticos'),
  ('354205','Comprador','3542','Compradores','comprador compradores arrematador no comercio'),
  ('354305','Analista de exportação e importação','3543','Analistas de comércio exterior','analista de exportacao e importacao analistas de comercio exterior'),
  ('354405','Leiloeiro','3544','Leiloeiros e avaliadores','leiloeiro leiloeiros e avaliadores pregoeiro preposto de leiloeiro'),
  ('354410','Avaliador de imóveis','3544','Leiloeiros e avaliadores','avaliador de imoveis leiloeiros e avaliadores avaliador de predios avaliador de propriedade'),
  ('354415','Avaliador de bens móveis','3544','Leiloeiros e avaliadores','avaliador de bens moveis leiloeiros e avaliadores avaliador de artes e antiguidades avaliador de automoveis avaliador de bens avaliador de joias avaliador judicial perito avaliador de bens moveis');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('354505','Corretor de seguros','3545','Corretores de seguros','corretor de seguros corretores de seguros securitario'),
  ('354605','Corretor de imóveis','3546','Corretores de imóveis e de grãos','corretor de imoveis corretores de imoveis e de graos assessor imobiliario consultor imobiliario'),
  ('354610','Corretor de grãos','3546','Corretores de imóveis e de grãos','corretor de graos corretores de imoveis e de graos corretor de cereais'),
  ('354705','Representante comercial autônomo','3547','Representantes comerciais autônomos','representante comercial autonomo representantes comerciais autonomos'),
  ('354805','Técnico em turismo','3548','Técnicos em serviços de turismo e organização de eventos','tecnico em turismo tecnicos em servicos de turismo e organizacao de eventos'),
  ('354810','Operador de turismo','3548','Técnicos em serviços de turismo e organização de eventos','operador de turismo tecnicos em servicos de turismo e organizacao de eventos agente de reservas supervisor de operacoes turisticas'),
  ('354815','Agente de viagem','3548','Técnicos em serviços de turismo e organização de eventos','agente de viagem tecnicos em servicos de turismo e organizacao de eventos consultor de viagem coordenador de turismo'),
  ('354820','Organizador de evento','3548','Técnicos em serviços de turismo e organização de eventos','organizador de evento tecnicos em servicos de turismo e organizacao de eventos gestor de evento tecnologo de evento'),
  ('354825','Cerimonialista','3548','Técnicos em serviços de turismo e organização de eventos','cerimonialista tecnicos em servicos de turismo e organizacao de eventos'),
  ('371105','Auxiliar de biblioteca','3711','Técnicos em biblioteconomia','auxiliar de biblioteca tecnicos em biblioteconomia assistente de biblioteca auxiliar de bibliotecario auxiliar de servicos bibliotecarios');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('371110','Técnico em biblioteconomia','3711','Técnicos em biblioteconomia','tecnico em biblioteconomia tecnicos em biblioteconomia tecnico de biblioteca tecnico de documentacao e informacao tecnico em documentacao tratador de documentos biblioteconomia'),
  ('371205','Colecionador de selos e moedas','3712','Técnicos em museologia e afins','colecionador de selos e moedas tecnicos em museologia e afins numismata'),
  ('371210','Técnico em museologia','3712','Técnicos em museologia e afins','tecnico em museologia tecnicos em museologia e afins tecnico de arquivo museologia'),
  ('371305','Técnico em programação visual','3713','Técnicos em artes gráficas','tecnico em programacao visual tecnicos em artes graficas'),
  ('371310','Técnico gráfico','3713','Técnicos em artes gráficas','tecnico grafico tecnicos em artes graficas tecnico de artes graficas'),
  ('371405','Recreador de acantonamento','3714','Recreadores','recreador de acantonamento recreadores conselheiro em acantonamento monitor de acampamento monitor de acantonamento'),
  ('371410','Recreador','3714','Recreadores','recreador recreadores go gentil organizador monitor de entretenimento monitor de esportes e lazer monitor de recreacao monitor infantil recreacionista'),
  ('372105','Diretor de fotografia','3721','Captadores de imagens em movimento','diretor de fotografia captadores de imagens em movimento'),
  ('372110','Iluminador (televisão)','3721','Captadores de imagens em movimento','iluminador televisao captadores de imagens em movimento'),
  ('372115','Operador de câmera de televisão','3721','Captadores de imagens em movimento','operador de camera de televisao captadores de imagens em movimento cameraman cinema operador de camera operador de camera de video');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('372205','Operador de rede de teleprocessamento','3722','Operadores de rede de teleprocessamento e afins','operador de rede de teleprocessamento operadores de rede de teleprocessamento e afins operador de rede de transmissao de dados operador de sistemas de informatica teleprocessamento operador de teleprocessamento'),
  ('372210','Radiotelegrafista','3722','Operadores de rede de teleprocessamento e afins','radiotelegrafista operadores de rede de teleprocessamento e afins operador de radiotelegrafo'),
  ('373105','Operador de mídia audiovisual','3731','Técnicos de operação de registros sonoro/audiovisuais','operador de midia audiovisual tecnicos de operacao de registros sonoro audiovisuais operador de audio operador de gravacao operador de mesa radio operador de radio operador de video tecnico de audio radio'),
  ('373130','Técnico de sistemas audiovisuais','3731','Técnicos de operação de registros sonoro/audiovisuais','tecnico de sistemas audiovisuais tecnicos de operacao de registros sonoro audiovisuais operador de externas operador de videoteipe tecnico de captacao de som tecnico de externas sistemas audiovisuais tecnico de sistema de televisao tecnico de transmissor de radio'),
  ('373135','Operador de controle mestre','3731','Técnicos de operação de registros sonoro/audiovisuais','operador de controle mestre tecnicos de operacao de registros sonoro audiovisuais controle mestre'),
  ('373140','Coordenador de programação','3731','Técnicos de operação de registros sonoro/audiovisuais','coordenador de programacao tecnicos de operacao de registros sonoro audiovisuais controlador de programacao'),
  ('373145','Assistente de operações audiovisuais','3731','Técnicos de operação de registros sonoro/audiovisuais','assistente de operacoes audiovisuais tecnicos de operacao de registros sonoro audiovisuais assistente de camera externa auxiliar de cinegrafia auxiliar de iluminacao auxiliar de unidade portatil externa auxiliar iluminador operador de cabos operador de microfone operador de unidade portatil externa tecnico de externas operacoes audiovisuais'),
  ('374105','Técnico em gravação de áudio','3741','Técnicos em áudio','tecnico em gravacao de audio tecnicos em audio assistente de estudio gravacao de audio auxiliar de estudio operador de estudio gravacao de audio operador de gravacao trilha sonora para filmes tecnico de gravacao de audio'),
  ('374110','Técnico em instalação de equipamentos de áudio','3741','Técnicos em áudio','tecnico em instalacao de equipamentos de audio tecnicos em audio auxiliar de instalacao equipamentos de radio auxiliar tecnico de montagem instalador de equipamentos de audio roadie assistente de palco tecnico de montagem'),
  ('374115','Técnico em masterização de áudio','3741','Técnicos em áudio','tecnico em masterizacao de audio tecnicos em audio engenheiro de master');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('374120','Projetista de som','3741','Técnicos em áudio','projetista de som tecnicos em audio desenhista de som diretor de som sound designer'),
  ('374125','Técnico em sonorização','3741','Técnicos em áudio','tecnico em sonorizacao tecnicos em audio'),
  ('374130','Técnico em mixagem de áudio','3741','Técnicos em áudio','tecnico em mixagem de audio tecnicos em audio mixador tecnico de mixagem'),
  ('374135','Projetista de sistemas de áudio','3741','Técnicos em áudio','projetista de sistemas de audio tecnicos em audio engenheiro projetista de audio projetista de audio tecnico em projeto de audio'),
  ('374140','Microfonista','3741','Técnicos em áudio','microfonista tecnicos em audio'),
  ('374145','Dj (disc jockey)','3741','Técnicos em áudio','dj disc jockey tecnicos em audio dee jay disc joquei discotecario'),
  ('374150','Sonoplasta','3741','Técnicos em áudio','sonoplasta tecnicos em audio'),
  ('374155','Analista musical','3741','Técnicos em áudio','analista musical tecnicos em audio programador musical'),
  ('374205','Cenotécnico (cinema, vídeo, televisão, teatro e espetáculos)','3742','Técnicos em cenografia','cenotecnico cinema video televisao teatro e espetaculos tecnicos em cenografia construtor de cenarios'),
  ('374210','Maquinista de cinema e vídeo','3742','Técnicos em cenografia','maquinista de cinema e video tecnicos em cenografia assistente de estudio cinema e video cenotecnico de filmagem operador de carrinho travelling operador de grua');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('374215','Maquinista de teatro e espetáculos','3742','Técnicos em cenografia','maquinista de teatro e espetaculos tecnicos em cenografia maquinista de cenario tecnico de palco tecnico de teatro'),
  ('374305','Operador de projetor cinematográfico','3743','Técnicos em operação de aparelhos de projeção','operador de projetor cinematografico tecnicos em operacao de aparelhos de projecao operador cinematografico operador de cabine cinematografica operador de projetor cinematografico e audio projecionista'),
  ('374310','Operador-mantenedor de projetor cinematográfico','3743','Técnicos em operação de aparelhos de projeção','operador mantenedor de projetor cinematografico tecnicos em operacao de aparelhos de projecao'),
  ('374405','Editor de mídia audiovisual','3744','Técnicos em montagem, edição e finalização de mídia audiovisual','editor de midia audiovisual tecnicos em montagem edicao e finalizacao de midia audiovisual editor de imagens editor de pos producao editor de tv e video editor de vt editor finalizador'),
  ('374410','Finalizador de filmes','3744','Técnicos em montagem, edição e finalização de mídia audiovisual','finalizador de filmes tecnicos em montagem edicao e finalizacao de midia audiovisual'),
  ('374415','Finalizador de vídeo','3744','Técnicos em montagem, edição e finalização de mídia audiovisual','finalizador de video tecnicos em montagem edicao e finalizacao de midia audiovisual compositor de imagens criador de efeitos especiais criador de efeitos visuais pos produtor de tv e video'),
  ('374420','Montador de filmes','3744','Técnicos em montagem, edição e finalização de mídia audiovisual','montador de filmes tecnicos em montagem edicao e finalizacao de midia audiovisual montador montador cinematografico montador de filmes de cinema'),
  ('374425','Diretor de imagens (tv)','3744','Técnicos em montagem, edição e finalização de mídia audiovisual','diretor de imagens tv tecnicos em montagem edicao e finalizacao de midia audiovisual diretor de corte diretor de tv dtv'),
  ('375105','Designer de interiores','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','designer de interiores designers de interiores de vitrines e visual merchandiser e afins nivel medio'),
  ('375110','Designer de vitrines','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','designer de vitrines designers de interiores de vitrines e visual merchandiser e afins nivel medio vitrinista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('375115','Visual merchandiser','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','visual merchandiser designers de interiores de vitrines e visual merchandiser e afins nivel medio'),
  ('375120','Decorador de eventos','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','decorador de eventos designers de interiores de vitrines e visual merchandiser e afins nivel medio decorador com baloes decorador de arte com baloes decorador de arte floral decorador de festas decorador de festas infantis decorador de lycra tensionada designer de eventos ornamentador de eventos'),
  ('375125','Produtor de moda','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','produtor de moda designers de interiores de vitrines e visual merchandiser e afins nivel medio assistente de producao moda consultor de estilo image designer personal stylist stylist'),
  ('375130','Profissional de organização (personal organizer)','3751','Designers de interiores, de vitrines e visual merchandiser e afins (nível médio)','profissional de organizacao personal organizer designers de interiores de vitrines e visual merchandiser e afins nivel medio consultor em organizacao organizador profissional'),
  ('376105','Dançarino tradicional','3761','Dançarinos tradicionais e populares','dancarino tradicional dancarinos tradicionais e populares bailarino de dancas folcloricas dancarino brincante dancarino de dancas de raiz dancarino de dancas folcloricas dancarino de dancas rituais folgazao sambista'),
  ('376110','Dançarino popular','3761','Dançarinos tradicionais e populares','dancarino popular dancarinos tradicionais e populares bailarinos de dancas parafolcloricas bailarinos etnicos bailarinos populares dancarino de rua dancarino de salao dancarinos de dancas parafolcloricas dancarinos etnicos dancarinos populares'),
  ('376205','Acrobata','3762','Artistas de circo (circenses)','acrobata artistas de circo circenses saltador'),
  ('376210','Artista aéreo','3762','Artistas de circo (circenses)','artista aereo artistas de circo circenses artista de corda artista de forca capilar artista de lira'),
  ('376215','Artista de circo (outros)','3762','Artistas de circo (circenses)','artista de circo outros artistas de circo circenses atirador de facas comedor de espada comedor de fogo pirofagista faquir globista homem bala partner circo pirofagista saltimbanco ventriloquo'),
  ('376220','Contorcionista','3762','Artistas de circo (circenses)','contorcionista artistas de circo circenses deslocador');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('376225','Domador de animais (circense)','3762','Artistas de circo (circenses)','domador de animais circense artistas de circo circenses treinador de animais circense'),
  ('376230','Equilibrista','3762','Artistas de circo (circenses)','equilibrista artistas de circo circenses aramista equilibrista funambulo paradista'),
  ('376235','Mágico','3762','Artistas de circo (circenses)','magico artistas de circo circenses ilusionista manipulador prestidigitador'),
  ('376240','Malabarista','3762','Artistas de circo (circenses)','malabarista artistas de circo circenses'),
  ('376245','Palhaço','3762','Artistas de circo (circenses)','palhaco artistas de circo circenses clown comico de circo excentrico tony de soiree'),
  ('376250','Titeriteiro','3762','Artistas de circo (circenses)','titeriteiro artistas de circo circenses bonequeiro mamulengueiro manipulador de bonecos marionetistas'),
  ('376255','Trapezista','3762','Artistas de circo (circenses)','trapezista artistas de circo circenses'),
  ('376305','Apresentador de eventos','3763','Apresentadores de eventos, programas e espetáculos','apresentador de eventos apresentadores de eventos programas e espetaculos animador de eventos apresentador animador de eventos apresentador de convencoes apresentador de espetaculos'),
  ('376310','Apresentador de festas populares','3763','Apresentadores de eventos, programas e espetáculos','apresentador de festas populares apresentadores de eventos programas e espetaculos animador de festas populares apresentador animador de festas populares comentarista de rodeio locutor de rodeio'),
  ('376315','Apresentador de programas de rádio','3763','Apresentadores de eventos, programas e espetáculos','apresentador de programas de radio apresentadores de eventos programas e espetaculos animador de radio apresentador animador de programas de radio');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('376320','Apresentador de programas de televisão','3763','Apresentadores de eventos, programas e espetáculos','apresentador de programas de televisao apresentadores de eventos programas e espetaculos animador de televisao apresentador animador de programas de televisao apresentador de telejornal'),
  ('376325','Apresentador de circo','3763','Apresentadores de eventos, programas e espetáculos','apresentador de circo apresentadores de eventos programas e espetaculos animador de circo apresentador animador de circo'),
  ('376330','Mestre de cerimonias','3763','Apresentadores de eventos, programas e espetáculos','mestre de cerimonias apresentadores de eventos programas e espetaculos'),
  ('376405','Modelo artístico','3764','Modelos','modelo artistico modelos estatua viva modelo fotografico de nu artistico modelo vivo'),
  ('376410','Modelo de modas','3764','Modelos','modelo de modas modelos manequim modelo de passarela modelo fashion'),
  ('376415','Modelo publicitário','3764','Modelos','modelo publicitario modelos modelo comercial modelo de detalhes modelo de editorial de moda modelo fotografico modelo fotografico de workshop'),
  ('377105','Atleta profissional (outras modalidades)','3771','Atletas profissionais','atleta profissional outras modalidades atletas profissionais atleta da ginastica atleta da natacao atleta de bodybare atleta de canoagem atleta de ciclismo atleta de escalada atleta de esgrima atleta de futvolei atleta de handebol atleta de nado sincronizado atleta de paraquedismo atleta de patinacao atleta de peteca atleta de polo aquatico atleta de remo atleta de skate atleta de squash atleta de surf e windsurf atleta de vela atleta de voleibol atleta do basquete atleta do beisebol atleta do hoquei peao de boiadeiro'),
  ('377110','Atleta profissional de futebol','3771','Atletas profissionais','atleta profissional de futebol atletas profissionais atacante no futebol atleta de futebol sete atleta de futsal esportista no futebol goleiro jogador de futebol meio campista no futebol zagueiro jogador de futebol'),
  ('377115','Atleta profissional de golfe','3771','Atletas profissionais','atleta profissional de golfe atletas profissionais golfista profissional jogador de golfe profissional profissional de golfe'),
  ('377120','Atleta profissional de luta','3771','Atletas profissionais','atleta profissional de luta atletas profissionais atleta de judo atleta de karate atleta de taichichuan jodoista judoca karateca lutador de aikido lutador de capoeira lutador de fullcontact lutador de hapkido lutador de karate lutador de kendo lutador de sumo lutador de taekwondo');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('377125','Atleta profissional de tênis','3771','Atletas profissionais','atleta profissional de tenis atletas profissionais atleta de tenis profissional esportista profissional de tenis jogador de tenis profissional jogador profissional de tenis tenista profissional'),
  ('377130','Jóquei','3771','Atletas profissionais','joquei atletas profissionais atleta do hipismo joquei profissional'),
  ('377135','Piloto de competição automobilística','3771','Atletas profissionais','piloto de competicao automobilistica atletas profissionais'),
  ('377140','Profissional de atletismo','3771','Atletas profissionais','profissional de atletismo atletas profissionais atleta de triatlo corredor fundista maratonista'),
  ('377145','Pugilista','3771','Atletas profissionais','pugilista atletas profissionais boxeador boxeur lutador profissional de boxe pugilista de luta livre'),
  ('377205','Árbitro desportivo','3772','Árbitros desportivos','arbitro desportivo arbitros desportivos'),
  ('377210','Árbitro de atletismo','3772','Árbitros desportivos','arbitro de atletismo arbitros desportivos arbitro geral de campo arbitro geral de pista arbitro geral de provas fora do estadio coordenador de camara de chegada oficial encarregado de painel de advertencia'),
  ('377215','Árbitro de basquete','3772','Árbitros desportivos','arbitro de basquete arbitros desportivos apontador basquete arbitro de basquetebol arbitro reserva basquete assistente de apontador basquete cronometrista basquete fiscal de basquetebol oficial de mesa basquete oficial de quadra basquete operador dos vinte e quatro segundos basquete'),
  ('377220','Árbitro de futebol','3772','Árbitros desportivos','arbitro de futebol arbitros desportivos arbitro assistente futebol arbitro central futebol arbitro reserva futebol observador futebol'),
  ('377225','Árbitro de futebol de salão','3772','Árbitros desportivos','arbitro de futebol de salao arbitros desportivos anotador futebol de salao arbitro de futsal cronometrista futebol de salao oficial de arbitragem futebol de salao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('377230','Árbitro de judô','3772','Árbitros desportivos','arbitro de judo arbitros desportivos anotador judo arbitro central judo arbitro lateral judo coordenador de area judo cronometrista judo oficial de mesa judo'),
  ('377235','Árbitro de karatê','3772','Árbitros desportivos','arbitro de karate arbitros desportivos anotador de pontuacao karate anotador karate arbitro central karate arbitro chefe de area karate arbitro reserva karate cronometrista karate juiz auxiliar karate'),
  ('377240','Árbitro de poló aquático','3772','Árbitros desportivos','arbitro de polo aquatico arbitros desportivos cronometrista de polo aquatico cronometrista de trinta e cinco segundos polo aquatico juiz de gol poloaquatico oficial de arbitragem poloaquatico'),
  ('377245','Árbitro de vôlei','3772','Árbitros desportivos','arbitro de volei arbitros desportivos apontador volei controlador de libero volei juiz de linha volei'),
  ('391105','Cronoanalista','3911','Planejadores, programadores e controladores de produção e manutenção','cronoanalista planejadores programadores e controladores de producao e manutencao calculista de tempos tecnico analista de estudos de tempo tecnico analista de processos de producao tecnico de tempos e metodos'),
  ('391110','Cronometrista','3911','Planejadores, programadores e controladores de produção e manutenção','cronometrista planejadores programadores e controladores de producao e manutencao apontador de tempo producao computometrista'),
  ('391115','Controlador de entrada e saída','3911','Planejadores, programadores e controladores de produção e manutenção','controlador de entrada e saida planejadores programadores e controladores de producao e manutencao'),
  ('391120','Planejista','3911','Planejadores, programadores e controladores de produção e manutenção','planejista planejadores programadores e controladores de producao e manutencao'),
  ('391125','Técnico de planejamento de produção','3911','Planejadores, programadores e controladores de produção e manutenção','tecnico de planejamento de producao planejadores programadores e controladores de producao e manutencao calculista de producao planejador de producao tecnico programador de controle de producao tecnico analista de pcp tecnico analista de producao tecnico analista de programacao tecnico de processo de fabricacao tecnico de producao tecnico de programacao de producao tecnico de programacao e controle da producao e expedicao tecnico em analise de controle de producao'),
  ('391130','Técnico de planejamento e programação da manutenção','3911','Planejadores, programadores e controladores de produção e manutenção','tecnico de planejamento e programacao da manutencao planejadores programadores e controladores de producao e manutencao analista de manutencao equipamentos industriais especialista de manutencao equipamentos industriais tecnico de programacao e controle de servico de manutencao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('391135','Técnico de matéria-prima e material','3911','Planejadores, programadores e controladores de produção e manutenção','tecnico de materia prima e material planejadores programadores e controladores de producao e manutencao programador e controlador de materiais tecnico analista de materiais'),
  ('391140','Analista de manutenção (equipamentos aéreos)','3911','Planejadores, programadores e controladores de produção e manutenção','analista de manutencao equipamentos aereos planejadores programadores e controladores de producao e manutencao'),
  ('391145','Analista de planejamento de manutenção','3911','Planejadores, programadores e controladores de produção e manutenção','analista de planejamento de manutencao planejadores programadores e controladores de producao e manutencao analista de controle tecnico de manutencao assistente de controle tecnico de manutencao assistente de planejamento de manutencao'),
  ('391205','Inspetor de qualidade','3912','Técnicos de controle da produção','inspetor de qualidade tecnicos de controle da producao agente de inspecao qualidade controlador de qualidade inspetor de chopp inspetor de ferramentas inspetor de fundicao inspetor de linha de montagem inspetor de linha de producao inspetor de linha de transmissao inspetor de linhas de cabos aereos inspetor de montagem inspetor de qualidade nas industrias inspetor de qualidade material inspetor geral de producao supervisor de operacoes na area de controle de producao tecnico de controle de qualidade'),
  ('391210','Técnico de garantia da qualidade','3912','Técnicos de controle da produção','tecnico de garantia da qualidade tecnicos de controle da producao analista de controle de qualidade analista de laboratorio de controle de qualidade tecnico analista de controle de produtos manufaturados tecnico analista de controle estatistico de qualidade tecnico analista de padroes de qualidade tecnico analista de pesquisa de controle de qualidade tecnico analista de qualidade tecnico analista de recebimento de pecas compradas'),
  ('391215','Operador de inspeção de qualidade','3912','Técnicos de controle da produção','operador de inspecao de qualidade tecnicos de controle da producao auxiliar de tecnico de controle de qualidade revisor de equipamentos controle de qualidade'),
  ('391220','Técnico de painel de controle','3912','Técnicos de controle da produção','tecnico de painel de controle tecnicos de controle da producao tecnico de controle interno na producao'),
  ('391225','Escolhedor de papel','3912','Técnicos de controle da produção','escolhedor de papel tecnicos de controle da producao'),
  ('391230','Técnico operacional de serviços de correios','3912','Técnicos de controle da produção','tecnico operacional de servicos de correios tecnicos de controle da producao'),
  ('395105','Técnico de apoio em pesquisa e desenvolvimento (exceto agropecuário e florestal)','3951','Técnicos de apoio em pesquisa e desenvolvimento','tecnico de apoio em pesquisa e desenvolvimento exceto agropecuario e florestal tecnicos de apoio em pesquisa e desenvolvimento tecnico de apoio em pesquisa e desenvolvimento de processos tecnico de apoio em pesquisa e desenvolvimento de produtos tecnico de apoio em pesquisa e desenvolvimento de tecnologias energeticas tecnico de apoio em pesquisa e desenvolvimento em telecomunicacoes');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('395110','Técnico de apoio em pesquisa e desenvolvimento agropecuário florestal','3951','Técnicos de apoio em pesquisa e desenvolvimento','tecnico de apoio em pesquisa e desenvolvimento agropecuario florestal tecnicos de apoio em pesquisa e desenvolvimento'),
  ('511105','Comissário de vôo','5111','Trabalhadores de segurança e atendimento aos usuários nos transportes','comissario de voo trabalhadores de seguranca e atendimento aos usuarios nos transportes aeromoca comissario de bordo inspetor de bordo'),
  ('511110','Comissário de trem','5111','Trabalhadores de segurança e atendimento aos usuários nos transportes','comissario de trem trabalhadores de seguranca e atendimento aos usuarios nos transportes'),
  ('511115','Taifeiro (exceto militares)','5111','Trabalhadores de segurança e atendimento aos usuários nos transportes','taifeiro exceto militares trabalhadores de seguranca e atendimento aos usuarios nos transportes'),
  ('511205','Fiscal de transportes coletivos (exceto trem)','5112','Fiscais e cobradores dos transportes coletivos','fiscal de transportes coletivos exceto trem fiscais e cobradores dos transportes coletivos agente de servicos de fiscalizacao de transportes coletivos e licenciamento de veiculos encarregado de trafego escalante fiscal de linha fiscal de onibus fiscal de operacao fiscal de trafego fiscal de viagens fiscal nos transportes fiscal rodoviario'),
  ('511210','Despachante de transportes coletivos (exceto trem)','5112','Fiscais e cobradores dos transportes coletivos','despachante de transportes coletivos exceto trem fiscais e cobradores dos transportes coletivos auxiliar de operacao despachante de embarque despachante de trafego despachante nos transportes encarregado de transporte coletivo exceto trem'),
  ('511215','Cobrador de transportes coletivos (exceto trem)','5112','Fiscais e cobradores dos transportes coletivos','cobrador de transportes coletivos exceto trem fiscais e cobradores dos transportes coletivos trocador'),
  ('511405','Guia de turismo','5114','Guias de turismo','guia de turismo guias de turismo guia de turismo especializado em atrativo turistico guia de turismo especializado em excursao internacional guia de turismo especializado em excursao nacional guia de turismo especializado em turismo regional'),
  ('511505','Condutor de turismo de aventura','5115','Condutores de turismo','condutor de turismo de aventura condutores de turismo'),
  ('511510','Condutor de turismo de pesca','5115','Condutores de turismo','condutor de turismo de pesca condutores de turismo piloteiro de turismo de pesca pirangueiro de turismo de pesca');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('511515','Condutor turismo náutico','5115','Condutores de turismo','condutor turismo nautico condutores de turismo barqueiro turismo nautico canoeiro turismo nautico jangadeiro turismo nautico'),
  ('512105','Empregado  doméstico  nos serviços gerais','5121','Trabalhadores dos serviços domésticos em geral','empregado domestico nos servicos gerais trabalhadores dos servicos domesticos em geral caseiro'),
  ('512110','Empregado doméstico  arrumador','5121','Trabalhadores dos serviços domésticos em geral','empregado domestico arrumador trabalhadores dos servicos domesticos em geral arrumador no servico domestico'),
  ('512115','Empregado doméstico  faxineiro','5121','Trabalhadores dos serviços domésticos em geral','empregado domestico faxineiro trabalhadores dos servicos domesticos em geral faxineiro no servico domestico'),
  ('512120','Empregado doméstico diarista','5121','Trabalhadores dos serviços domésticos em geral','empregado domestico diarista trabalhadores dos servicos domesticos em geral'),
  ('513105','Mordomo de residência','5131','Mordomos e governantas','mordomo de residencia mordomos e governantas governanta de residencia'),
  ('513110','Mordomo de hotelaria','5131','Mordomos e governantas','mordomo de hotelaria mordomos e governantas'),
  ('513115','Governanta de hotelaria','5131','Mordomos e governantas','governanta de hotelaria mordomos e governantas assistente de governanta governanta executiva'),
  ('513205','Cozinheiro geral','5132','Cozinheiros','cozinheiro geral cozinheiros cozinheiro de restaurante merendeiro'),
  ('513210','Cozinheiro do serviço doméstico','5132','Cozinheiros','cozinheiro do servico domestico cozinheiros');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('513220','Cozinheiro de hospital','5132','Cozinheiros','cozinheiro de hospital cozinheiros cozinheiro hospitalar'),
  ('513225','Cozinheiro de embarcações','5132','Cozinheiros','cozinheiro de embarcacoes cozinheiros cozinheiro de bordo'),
  ('513305','Camareiro de teatro','5133','Camareiros, roupeiros e afins','camareiro de teatro camareiros roupeiros e afins camareiro a de teatro guarda roupeiro de teatro roupeiro de teatro'),
  ('513310','Camareiro de televisão','5133','Camareiros, roupeiros e afins','camareiro de televisao camareiros roupeiros e afins camareiro a de televisao encarregado de guarda roupa de televisao guarda roupeiro de televisao roupeiro de televisao'),
  ('513315','Camareiro  de hotel','5133','Camareiros, roupeiros e afins','camareiro de hotel camareiros roupeiros e afins arrumadeira de hotel arrumador de hotel camareira de hotel'),
  ('513320','Camareiro de embarcações','5133','Camareiros, roupeiros e afins','camareiro de embarcacoes camareiros roupeiros e afins camareiro no transporte maritimo e fluvial comissario de bordo no transporte maritimo'),
  ('513325','Guarda-roupeiro de cinema','5133','Camareiros, roupeiros e afins','guarda roupeiro de cinema camareiros roupeiros e afins encarregado de guarda roupa de cinema roupeiro de cinema tecnica de cinema'),
  ('513405','Garçom','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','garcom trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria atendente de buffet atendente de mesa auxiliar de maitre garcao garcom de bar passador de guarnicao'),
  ('513410','Sommelier','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','sommelier trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria atendente de estabelecimento com cervejas artesanais cachacier cachacista degustador de vinho escancao especialista em cerveja especialista em vinho garcom servicos de vinhos organizador de degustacoes e harmonizacoes de bebidas sommelier de cachaca sommelier de cerveja sommelier de saque sommelier de vinho'),
  ('513415','Cumim','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','cumim trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria auxiliar de garcom auxiliar de mesa em restaurantes hoteis e outros carregador de utensilios de cozinha');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('513420','Barman','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','barman trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria atendente de bar auxiliar de barman balconista de bar preparador de drinques e bebidas'),
  ('513425','Copeiro','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','copeiro trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria auxiliar de servico de copa chefe da copa copeiro de bar copeiro de eventos copeiro de hotel copeiro de lanchonete copeiro de restaurante'),
  ('513430','Copeiro de hospital','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','copeiro de hospital trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria'),
  ('513435','Atendente de lanchonete','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','atendente de lanchonete trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria ajudante auxiliar de bar ajudante auxiliar de lanchonete atendente de balcao de cafe balconista de lanchonete cafeteiro cantineiro escola chapista de lanchonete servente de lanche'),
  ('513440','Barista','5134','Trabalhadores no atendimento em estabelecimentos de serviços de alimentação, bebidas e hotelaria','barista trabalhadores no atendimento em estabelecimentos de servicos de alimentacao bebidas e hotelaria atendente barista atendente de cafeteria'),
  ('513505','Auxiliar nos serviços de alimentação','5135','Trabalhadores auxiliares nos serviços de alimentação','auxiliar nos servicos de alimentacao trabalhadores auxiliares nos servicos de alimentacao ajudante de churrasqueiro ajudante de confeiteiro ajudante de cozinha ajudante de padeiro ajudante de pizzaiolo ajudante de sushiman auxiliar de churrasqueiro auxiliar de confeiteiro auxiliar de cozinha auxiliar de padeiro auxiliar de pizzaiolo auxiliar de sushiman forneiro pizzaria lavador de pratos saladeiro salgadeiro'),
  ('513605','Churrasqueiro','5136','Churrasqueiros, pizzaiolos e sushimen','churrasqueiro churrasqueiros pizzaiolos e sushimen'),
  ('513610','Pizzaiolo','5136','Churrasqueiros, pizzaiolos e sushimen','pizzaiolo churrasqueiros pizzaiolos e sushimen'),
  ('513615','Sushiman','5136','Churrasqueiros, pizzaiolos e sushimen','sushiman churrasqueiros pizzaiolos e sushimen'),
  ('514105','Ascensorista','5141','Trabalhadores nos serviços de administração de edifícios','ascensorista trabalhadores nos servicos de administracao de edificios cabineiro de elevador encarregado de elevador operador de elevador');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('514110','Garagista','5141','Trabalhadores nos serviços de administração de edifícios','garagista trabalhadores nos servicos de administracao de edificios encarregado de garagem manobrista'),
  ('514115','Sacristão','5141','Trabalhadores nos serviços de administração de edifícios','sacristao trabalhadores nos servicos de administracao de edificios fiscal de capela'),
  ('514120','Zelador de edifício','5141','Trabalhadores nos serviços de administração de edifícios','zelador de edificio trabalhadores nos servicos de administracao de edificios zelador'),
  ('514205','Coletor de lixo domiciliar','5142','Trabalhadores nos serviços de coleta de resíduos, de limpeza e conservação de áreas públicas','coletor de lixo domiciliar trabalhadores nos servicos de coleta de residuos de limpeza e conservacao de areas publicas agente de coleta de lixo coletor de lixo lixeiro'),
  ('514215','Varredor de rua','5142','Trabalhadores nos serviços de coleta de resíduos, de limpeza e conservação de áreas públicas','varredor de rua trabalhadores nos servicos de coleta de residuos de limpeza e conservacao de areas publicas gari margarida'),
  ('514225','Trabalhador de serviços de limpeza e conservação de áreas públicas','5142','Trabalhadores nos serviços de coleta de resíduos, de limpeza e conservação de áreas públicas','trabalhador de servicos de limpeza e conservacao de areas publicas trabalhadores nos servicos de coleta de residuos de limpeza e conservacao de areas publicas'),
  ('514230','Coletor de resíduos sólidos de serviços de saúde','5142','Trabalhadores nos serviços de coleta de resíduos, de limpeza e conservação de áreas públicas','coletor de residuos solidos de servicos de saude trabalhadores nos servicos de coleta de residuos de limpeza e conservacao de areas publicas coletor de lixo hospitalar coletor de residuos de saude coletor de residuos hospitalares'),
  ('514305','Limpador de vidros','5143','Trabalhadores nos  serviços de manutenção de edificações','limpador de vidros trabalhadores nos servicos de manutencao de edificacoes cordeiro limpeza de vidros lavador de fachadas lavador de vidros limpador de janelas'),
  ('514310','Auxiliar de manutenção predial','5143','Trabalhadores nos  serviços de manutenção de edificações','auxiliar de manutencao predial trabalhadores nos servicos de manutencao de edificacoes auxiliar de manutencao de edificacoes auxiliar de manutencao eletrica e hidraulica'),
  ('514315','Limpador de fachadas','5143','Trabalhadores nos  serviços de manutenção de edificações','limpador de fachadas trabalhadores nos servicos de manutencao de edificacoes conservador de fachadas cordista limpador de fachadas com jato operador de balancim');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('514320','Faxineiro','5143','Trabalhadores nos  serviços de manutenção de edificações','faxineiro trabalhadores nos servicos de manutencao de edificacoes auxiliar de limpeza servente de limpeza'),
  ('514325','Trabalhador da manutenção de edificações','5143','Trabalhadores nos  serviços de manutenção de edificações','trabalhador da manutencao de edificacoes trabalhadores nos servicos de manutencao de edificacoes auxiliar de conservacao de barragens auxiliar de conservacao de obras civis auxiliar de manutencao de edificios oficial de manutencao oficial de manutencao predial oficial de servicos diversos na manutencao de edificacoes oficial de servicos gerais na manutencao de edificacoes trabalhador de manutencao de edificios trabalhador na conservacao de edificios'),
  ('514330','Limpador de piscinas','5143','Trabalhadores nos  serviços de manutenção de edificações','limpador de piscinas trabalhadores nos servicos de manutencao de edificacoes piscineiro'),
  ('515105','Agente comunitário de saúde','5151','Trabalhadores em serviços de promoção e apoio à saúde','agente comunitario de saude trabalhadores em servicos de promocao e apoio a saude agente de saude visitador de saude visitador de saude em domicilio'),
  ('515110','Atendente de enfermagem','5151','Trabalhadores em serviços de promoção e apoio à saúde','atendente de enfermagem trabalhadores em servicos de promocao e apoio a saude atendente de bercario atendente de centro cirurgico atendente de enfermagem no servico domestico atendente de hospital atendente de servico de saude atendente de servico medico atendente hospitalar atendente enfermeiro maqueiro de hospital maqueiro hospitalar padioleiro enfermeiro'),
  ('515115','Parteira leiga','5151','Trabalhadores em serviços de promoção e apoio à saúde','parteira leiga trabalhadores em servicos de promocao e apoio a saude assistente de parto parteira parteira pratica'),
  ('515120','Visitador sanitário','5151','Trabalhadores em serviços de promoção e apoio à saúde','visitador sanitario trabalhadores em servicos de promocao e apoio a saude auxiliar de sanitarista educador sanitario imunizador vigilante de saude visitador sanitario domiciliar'),
  ('515125','Agente indígena de saúde','5151','Trabalhadores em serviços de promoção e apoio à saúde','agente indigena de saude trabalhadores em servicos de promocao e apoio a saude'),
  ('515130','Agente indígena de saneamento','5151','Trabalhadores em serviços de promoção e apoio à saúde','agente indigena de saneamento trabalhadores em servicos de promocao e apoio a saude'),
  ('515135','Socorrista (exceto médicos e enfermeiros)','5151','Trabalhadores em serviços de promoção e apoio à saúde','socorrista exceto medicos e enfermeiros trabalhadores em servicos de promocao e apoio a saude auxiliar de enfermagem socorrista bombeiro resgatista bombeiro socorrista resgatista resgatista socorrista tecnico em enfermagem socorrista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('515140','Agente de combate às endemias','5151','Trabalhadores em serviços de promoção e apoio à saúde','agente de combate as endemias trabalhadores em servicos de promocao e apoio a saude agente de controle de vetores agente de contrrole de dengue guarda de endemias'),
  ('515205','Auxiliar de banco de sangue','5152','Auxiliares de laboratório da saúde','auxiliar de banco de sangue auxiliares de laboratorio da saude flebotomista'),
  ('515210','Auxiliar de farmácia de manipulação','5152','Auxiliares de laboratório da saúde','auxiliar de farmacia de manipulacao auxiliares de laboratorio da saude'),
  ('515215','Auxiliar de laboratório de análises clínicas','5152','Auxiliares de laboratório da saúde','auxiliar de laboratorio de analises clinicas auxiliares de laboratorio da saude auxiliar tecnico em patologia cinica'),
  ('515220','Auxiliar de laboratório de imunobiológicos','5152','Auxiliares de laboratório da saúde','auxiliar de laboratorio de imunobiologicos auxiliares de laboratorio da saude'),
  ('515225','Auxiliar de produção farmacêutica','5152','Auxiliares de laboratório da saúde','auxiliar de producao farmaceutica auxiliares de laboratorio da saude'),
  ('515305','Educador social','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','educador social trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei arte educador educador de rua educador social de rua instrutor educacional orientador socio educativo'),
  ('515310','Agente de ação social','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','agente de acao social trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei agente de protecao social agente de protecao social de rua agente social'),
  ('515315','Monitor de dependente químico','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','monitor de dependente quimico trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei conselheiro de dependente quimico consultor em dependencia quimica'),
  ('515320','Conselheiro tutelar','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','conselheiro tutelar trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('515325','Sócioeducador','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','socioeducador trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei agente de apoio socioeducativo agente de seguranca socioeducativa agente educacional atendente de reintegracao social'),
  ('515330','Monitor de ressocialização prisional','5153','Trabalhadores de atenção, defesa e proteção a pessoas em situação de risco e adolescentes em conflito com a lei','monitor de ressocializacao prisional trabalhadores de atencao defesa e protecao a pessoas em situacao de risco e adolescentes em conflito com a lei agente de ressocializacao prisional monitor disciplinar prisional'),
  ('516105','Barbeiro','5161','Trabalhadores nos serviços de embelezamento e higiene','barbeiro trabalhadores nos servicos de embelezamento e higiene'),
  ('516110','Cabeleireiro','5161','Trabalhadores nos serviços de embelezamento e higiene','cabeleireiro trabalhadores nos servicos de embelezamento e higiene ajudante de cabeleireiro auxiliar de cabeleireiro cabeleireiro afro cabeleireiro escovista cabeleireiro feminino cabeleireiro masculino cabeleireiro penteador cabeleireiro tinturista cabeleireiro unissex'),
  ('516120','Manicure/pedicure','5161','Trabalhadores nos serviços de embelezamento e higiene','manicure pedicure trabalhadores nos servicos de embelezamento e higiene manicuro'),
  ('516125','Maquiador','5161','Trabalhadores nos serviços de embelezamento e higiene','maquiador trabalhadores nos servicos de embelezamento e higiene maquiador social maquilador'),
  ('516130','Maquiador de caracterização','5161','Trabalhadores nos serviços de embelezamento e higiene','maquiador de caracterizacao trabalhadores nos servicos de embelezamento e higiene maquiador artistico maquiador de cinema teatro e tv'),
  ('516145','Designer de unhas','5161','Trabalhadores nos serviços de embelezamento e higiene','designer de unhas trabalhadores nos servicos de embelezamento e higiene nail designer porcelanista tecnico em unhas'),
  ('516150','Designer de sobrancelhas','5161','Trabalhadores nos serviços de embelezamento e higiene','designer de sobrancelhas trabalhadores nos servicos de embelezamento e higiene'),
  ('516155','Designer de cílios','5161','Trabalhadores nos serviços de embelezamento e higiene','designer de cilios trabalhadores nos servicos de embelezamento e higiene extensionista de cilios lash designer');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('516205','Babá','5162','Cuidadores de crianças, jovens, adultos e idosos','baba cuidadores de criancas jovens adultos e idosos baby sitter pajem baby sitter em inicio de carreira'),
  ('516210','Cuidador de idosos','5162','Cuidadores de crianças, jovens, adultos e idosos','cuidador de idosos cuidadores de criancas jovens adultos e idosos acompanhante de idosos cuidador de pessoas idosas e dependentes cuidador de idosos domiciliar cuidador de idosos institucional gero sitter'),
  ('516215','Mãe social','5162','Cuidadores de crianças, jovens, adultos e idosos','mae social cuidadores de criancas jovens adultos e idosos mae crecheira mae substituta'),
  ('516220','Cuidador em saúde','5162','Cuidadores de crianças, jovens, adultos e idosos','cuidador em saude cuidadores de criancas jovens adultos e idosos'),
  ('516305','Lavadeiro, em geral','5163','Tintureiros, lavadeiros e afins, a máquina','lavadeiro em geral tintureiros lavadeiros e afins a maquina'),
  ('516310','Lavador de roupas  a maquina','5163','Tintureiros, lavadeiros e afins, a máquina','lavador de roupas a maquina tintureiros lavadeiros e afins a maquina auxiliar de lavador de roupas a maquina industrial lavador de roupa hospitalar lavador de roupas a maquina industrial operador de centrifuga de roupas operador de maquina de lavar roupas em geral operador de secadora de roupas'),
  ('516315','Lavador de artefatos de tapeçaria','5163','Tintureiros, lavadeiros e afins, a máquina','lavador de artefatos de tapecaria tintureiros lavadeiros e afins a maquina ajudante de lavador de tapetes ajudante de lavanderia de artefatos da tapecaria auxiliar de lavador de tapetes lavador de tapetes operador de lavadora de tapetes'),
  ('516320','Limpador a seco, à máquina','5163','Tintureiros, lavadeiros e afins, a máquina','limpador a seco a maquina tintureiros lavadeiros e afins a maquina'),
  ('516325','Passador de roupas em geral','5163','Tintureiros, lavadeiros e afins, a máquina','passador de roupas em geral tintureiros lavadeiros e afins a maquina passador de roupas a prensa passador de roupas em calandra passador de roupas em manequim'),
  ('516330','Tingidor de roupas','5163','Tintureiros, lavadeiros e afins, a máquina','tingidor de roupas tintureiros lavadeiros e afins a maquina');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('516335','Conferente-expedidor de roupas (lavanderias)','5163','Tintureiros, lavadeiros e afins, a máquina','conferente expedidor de roupas lavanderias tintureiros lavadeiros e afins a maquina'),
  ('516340','Atendente de lavanderia','5163','Tintureiros, lavadeiros e afins, a máquina','atendente de lavanderia tintureiros lavadeiros e afins a maquina'),
  ('516345','Auxiliar de lavanderia','5163','Tintureiros, lavadeiros e afins, a máquina','auxiliar de lavanderia tintureiros lavadeiros e afins a maquina'),
  ('516405','Lavador de roupas','5164','Lavadores e passadores de roupa, a mão','lavador de roupas lavadores e passadores de roupa a mao lavador de roupa a seco'),
  ('516410','Limpador de roupas a seco, à mão','5164','Lavadores e passadores de roupa, a mão','limpador de roupas a seco a mao lavadores e passadores de roupa a mao'),
  ('516415','Passador de roupas, à mão','5164','Lavadores e passadores de roupa, a mão','passador de roupas a mao lavadores e passadores de roupa a mao passador no servico do vestuario passador a ferro a vapor passador de amostras de roupas passador de roupas passador de tecidos'),
  ('516505','Agente funerário','5165','Trabalhadores dos serviços funerários','agente funerario trabalhadores dos servicos funerarios agente funerario tanatopraxista atendente funerario auxiliar de funeraria'),
  ('516605','Operador de forno (serviços funerários)','5166','Trabalhadores auxiliares dos serviços funerários','operador de forno servicos funerarios trabalhadores auxiliares dos servicos funerarios crematorio'),
  ('516610','Sepultador','5166','Trabalhadores auxiliares dos serviços funerários','sepultador trabalhadores auxiliares dos servicos funerarios coveiro oficial de obras sepultador'),
  ('516705','Astrólogo','5167','Astrólogos e numerólogos','astrologo astrologos e numerologos cosmoanalista');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('516710','Numerólogo','5167','Astrólogos e numerólogos','numerologo astrologos e numerologos'),
  ('516805','Esotérico','5168','Esotéricos e paranormais','esoterico esotericos e paranormais analista kirlian cartomante cristalomante frenologo leitor de oraculos quirologo quiromante radioestesista rumenal tarologo vidente'),
  ('516810','Paranormal','5168','Esotéricos e paranormais','paranormal esotericos e paranormais parapsicologo'),
  ('516905','Tatuador','5169','Trabalhadores nos serviços de arte corporal','tatuador trabalhadores nos servicos de arte corporal'),
  ('516910','Micropigmentador','5169','Trabalhadores nos serviços de arte corporal','micropigmentador trabalhadores nos servicos de arte corporal'),
  ('516915','Body piercer','5169','Trabalhadores nos serviços de arte corporal','body piercer trabalhadores nos servicos de arte corporal piercer'),
  ('517105','Bombeiro de aeródromo','5171','Bombeiros, salva-vidas e afins','bombeiro de aerodromo bombeiros salva vidas e afins bombeiro de aeroporto'),
  ('517110','Bombeiro civil','5171','Bombeiros, salva-vidas e afins','bombeiro civil bombeiros salva vidas e afins agente de investigacao de incendio bombeiro de empresas particulares bombeiro de estabelecimentos comerciais bombeiro de estabelecimentos industriais bombeiro de seguranca do trabalho'),
  ('517115','Salva-vidas','5171','Bombeiros, salva-vidas e afins','salva vidas bombeiros salva vidas e afins guarda vidas salva surf'),
  ('517120','Brigadista florestal','5171','Bombeiros, salva-vidas e afins','brigadista florestal bombeiros salva vidas e afins chefe de esquadrao');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('517125','Chefe de brigada','5171','Bombeiros, salva-vidas e afins','chefe de brigada bombeiros salva vidas e afins gerente de fogo'),
  ('517130','Agente de proteção e defesa civil','5171','Bombeiros, salva-vidas e afins','agente de protecao e defesa civil bombeiros salva vidas e afins agente de protecao e defesa civil operacional'),
  ('517205','Agente de polícia federal','5172','Policiais, guardas-civis municipais e agentes de trânsito','agente de policia federal policiais guardas civis municipais e agentes de transito'),
  ('517210','Policial rodoviário federal','5172','Policiais, guardas-civis municipais e agentes de trânsito','policial rodoviario federal policiais guardas civis municipais e agentes de transito inspetor de policia rodoviaria federal'),
  ('517215','Guarda-civil municipal','5172','Policiais, guardas-civis municipais e agentes de trânsito','guarda civil municipal policiais guardas civis municipais e agentes de transito guarda civil metropolitano'),
  ('517220','Agente de trânsito','5172','Policiais, guardas-civis municipais e agentes de trânsito','agente de transito policiais guardas civis municipais e agentes de transito agente de transporte e transito auxiliar de trafego operador de trafego'),
  ('517225','Policial legislativo','5172','Policiais, guardas-civis municipais e agentes de trânsito','policial legislativo policiais guardas civis municipais e agentes de transito agente de policia legislativa policial legislativo federal'),
  ('517230','Policial penal','5172','Policiais, guardas-civis municipais e agentes de trânsito','policial penal policiais guardas civis municipais e agentes de transito agente de execucao penal agente de seguranca penitenciaria agente penitenciario guarda de presidio inspetor penitenciario'),
  ('517235','Guarda portuário','5172','Policiais, guardas-civis municipais e agentes de trânsito','guarda portuario policiais guardas civis municipais e agentes de transito agente da guarda portuaria inspetor de guarda portuaria rondante de guarda portuaria'),
  ('517305','Vigilante de proteção de aeroporto','5173','Vigilantes e guardas de segurança','vigilante de protecao de aeroporto vigilantes e guardas de seguranca vigilante de aeroporto');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('517310','Agente de segurança','5173','Vigilantes e guardas de segurança','agente de seguranca vigilantes e guardas de seguranca seguranca comunitario seguranca de evento seguranca pessoal'),
  ('517320','Vigia florestal','5173','Vigilantes e guardas de segurança','vigia florestal vigilantes e guardas de seguranca guarda rural guarda territorial inspetor de guarda territorial mateiro guarda florestal'),
  ('517325','Vigia portuário','5173','Vigilantes e guardas de segurança','vigia portuario vigilantes e guardas de seguranca'),
  ('517330','Vigilante','5173','Vigilantes e guardas de segurança','vigilante vigilantes e guardas de seguranca agente de seguranca ferroviaria assistente de seguranca auxiliar de seguranca auxiliar de servico de seguranca encarregado de portaria e seguranca encarregado de seguranca encarregado de vigilancia organizacoes particulares de seguranca fiscal de seguranca fiscal de vigilancia organizacoes particulares de seguranca fiscal de vigilancia bancaria guarda de banco organizacoes particulares de seguranca guarda de seguranca guarda de seguranca empresa particular de seguranca guarda de vigilancia guarda ferroviario guarda valores guarda vigia guarda civil guarda costas inspetor de vigilancia ronda organizacoes particulares de seguranca rondante organizacoes particulares de seguranca vigilante bancario'),
  ('517405','Porteiro (hotel)','5174','Porteiros, vigias e afins','porteiro hotel porteiros vigias e afins atendente de portaria de hotel capitao porteiro'),
  ('517410','Porteiro de edifícios','5174','Porteiros, vigias e afins','porteiro de edificios porteiros vigias e afins guariteiro porteiro porteiro industrial'),
  ('517415','Agente de portaria','5174','Porteiros, vigias e afins','agente de portaria porteiros vigias e afins controlador de acesso medidor de temperatura corporal porteiro de locais de diversao'),
  ('517420','Vigia','5174','Porteiros, vigias e afins','vigia porteiros vigias e afins vigia de rua vigia noturno'),
  ('517425','Fiscal de loja','5174','Porteiros, vigias e afins','fiscal de loja porteiros vigias e afins assistente de prevencao de perdas fiscal de piso fiscal de prevencao de perdas monitor de prevencao de perdas'),
  ('519105','Ciclista mensageiro','5191','Motociclistas e ciclistas de entregas rápidas','ciclista mensageiro motociclistas e ciclistas de entregas rapidas bikeboy condutor de bicicleta no transporte de mercadorias');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('519110','Motofretista','5191','Motociclistas e ciclistas de entregas rápidas','motofretista motociclistas e ciclistas de entregas rapidas'),
  ('519115','Mototaxista','5191','Motociclistas e ciclistas de entregas rápidas','mototaxista motociclistas e ciclistas de entregas rapidas'),
  ('519205','Catador de material reciclável','5192','Trabalhadores da coleta e seleção de material reciclável','catador de material reciclavel trabalhadores da coleta e selecao de material reciclavel agente de reciclagem de materiais catador de ferro velho catador de papel e papelao catador de sucata catador de vasilhame coletor de materiais reciclaveis enfardador de sucata cooperativa'),
  ('519210','Selecionador de material reciclável','5192','Trabalhadores da coleta e seleção de material reciclável','selecionador de material reciclavel trabalhadores da coleta e selecao de material reciclavel separador de material reciclavel separador de sucata triador de material reciclavel triador de sucata'),
  ('519215','Operador de prensa de material reciclável','5192','Trabalhadores da coleta e seleção de material reciclável','operador de prensa de material reciclavel trabalhadores da coleta e selecao de material reciclavel enfardador de material de sucata cooperativa prenseiro prensista'),
  ('519305','Auxiliar de veterinário','5193','Trabalhadores de serviços veterinários, de higiene e estética de animais domésticos','auxiliar de veterinario trabalhadores de servicos veterinarios de higiene e estetica de animais domesticos'),
  ('519310','Esteticista de animais domésticos','5193','Trabalhadores de serviços veterinários, de higiene e estética de animais domésticos','esteticista de animais domesticos trabalhadores de servicos veterinarios de higiene e estetica de animais domesticos'),
  ('519315','Banhista de animais domésticos','5193','Trabalhadores de serviços veterinários, de higiene e estética de animais domésticos','banhista de animais domesticos trabalhadores de servicos veterinarios de higiene e estetica de animais domesticos'),
  ('519320','Tosador de animais domésticos','5193','Trabalhadores de serviços veterinários, de higiene e estética de animais domésticos','tosador de animais domesticos trabalhadores de servicos veterinarios de higiene e estetica de animais domesticos'),
  ('519805','Profissional do sexo','5198','Profissionais do sexo','profissional do sexo profissionais do sexo garota de programa garoto de programa meretriz messalina miche mulher da vida prostituta trabalhador do sexo');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('519905','Cartazeiro','5199','Outros trabalhadores dos serviços','cartazeiro outros trabalhadores dos servicos colador de cartazes colocador de cartazes colocador de paineis emendador de cartazes instalador de paineis panfleteiro plaqueiro propagandista'),
  ('519910','Controlador de pragas','5199','Outros trabalhadores dos serviços','controlador de pragas outros trabalhadores dos servicos aplicador de inseticida dedetizador descupinizador desinfestador desratizador'),
  ('519915','Engraxate','5199','Outros trabalhadores dos serviços','engraxate outros trabalhadores dos servicos lustrador engraxate polidor de artefatos de couro polidor de calcados'),
  ('519920','Gandula','5199','Outros trabalhadores dos serviços','gandula outros trabalhadores dos servicos enxugador de quadra pegador de bola rodoboy'),
  ('519925','Guardador de veículos','5199','Outros trabalhadores dos serviços','guardador de veiculos outros trabalhadores dos servicos flanelinha guardador autonomo de veiculos guardador de carro orientador de trafego para estacionamento'),
  ('519930','Lavador de garrafas, vidros e outros utensílios','5199','Outros trabalhadores dos serviços','lavador de garrafas vidros e outros utensilios outros trabalhadores dos servicos'),
  ('519935','Lavador de veículos','5199','Outros trabalhadores dos serviços','lavador de veiculos outros trabalhadores dos servicos ajudante de lavador de automovel ajudante de polidor de veiculos enxugador de veiculos enxugador e acabador na lavagem de veiculos lavador de automoveis lavador de carros lavador de onibus limpador de avioes bondes coletivos onibus e trens operador de lavador de veiculos polidor de automoveis polidor de veiculos'),
  ('519940','Leiturista','5199','Outros trabalhadores dos serviços','leiturista outros trabalhadores dos servicos anotador de consumo de energia eletrica agua e gas encarregado de servicos de leitura e verificacao de consumo de energia eletrica agua e gas hidrometrista leitor de hidrometro leitor de medidores de agua gas e energia eletrica'),
  ('519945','Recepcionista de casas de espetáculos','5199','Outros trabalhadores dos serviços','recepcionista de casas de espetaculos outros trabalhadores dos servicos indicador lanterninha vagalume'),
  ('521105','Vendedor em comércio atacadista','5211','Operadores do comércio em lojas e mercados','vendedor em comercio atacadista operadores do comercio em lojas e mercados');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('521110','Vendedor de comércio varejista','5211','Operadores do comércio em lojas e mercados','vendedor de comercio varejista operadores do comercio em lojas e mercados consultor de vendas operador de vendas lojas vendedor no comercio de mercadorias vendedor interno'),
  ('521115','Promotor de vendas','5211','Operadores do comércio em lojas e mercados','promotor de vendas operadores do comercio em lojas e mercados'),
  ('521120','Demonstrador de mercadorias','5211','Operadores do comércio em lojas e mercados','demonstrador de mercadorias operadores do comercio em lojas e mercados'),
  ('521125','Repositor de mercadorias','5211','Operadores do comércio em lojas e mercados','repositor de mercadorias operadores do comercio em lojas e mercados arrumador de prateleiras em supermercados arrumador de prateleiras no comercio repositor em supermercados'),
  ('521130','Atendente de farmácia - balconista','5211','Operadores do comércio em lojas e mercados','atendente de farmacia balconista operadores do comercio em lojas e mercados ajudante de farmacia'),
  ('521135','Frentista','5211','Operadores do comércio em lojas e mercados','frentista operadores do comercio em lojas e mercados atendente de posto de gasolina bombeiro de posto de gasolina'),
  ('521140','Atendente de lojas e mercados','5211','Operadores do comércio em lojas e mercados','atendente de lojas e mercados operadores do comercio em lojas e mercados atendente balconista atendente de balcao atendente de lojas atendente de padaria atendente de peixaria atendente do setor de frios e laticinios atendente do setor de hortifrutigranjeiros atendente do setor de rotisserie pratos prontos atendente do setor de vinhos balconista'),
  ('523105','Instalador de cortinas e persianas, portas sanfonadas e boxe','5231','Instaladores de produtos e acessórios','instalador de cortinas e persianas portas sanfonadas e boxe instaladores de produtos e acessorios'),
  ('523110','Instalador de som e acessórios de veículos','5231','Instaladores de produtos e acessórios','instalador de som e acessorios de veiculos instaladores de produtos e acessorios instalador de pelicula solar insulfilm'),
  ('523115','Chaveiro','5231','Instaladores de produtos e acessórios','chaveiro instaladores de produtos e acessorios montador de fechaduras');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('523120','Aplicador de vinil autoadesivo','5231','Instaladores de produtos e acessórios','aplicador de vinil autoadesivo instaladores de produtos e acessorios adesivador aplicador de adesivos aplicador de adesivos em superficies aplicador de autoadesivo envelopador instalador de vinil adesivo'),
  ('523125','Estampador de placa de identificação veicular (epiv)','5231','Instaladores de produtos e acessórios','estampador de placa de identificacao veicular epiv instaladores de produtos e acessorios'),
  ('524105','Vendedor em domicílio','5241','Vendedores em domicílio','vendedor em domicilio vendedores em domicilio vendedor de consorcio vendedor de livros vendedor de plano de saude vendedor de servicos vendedor orcamentista vendedor por catalogos vendedor porta a porta'),
  ('524205','Feirante','5242','Vendedores em bancas, quiosques e barracas','feirante vendedores em bancas quiosques e barracas auxiliar de feirante'),
  ('524210','Jornaleiro (em banca de jornal)','5242','Vendedores em bancas, quiosques e barracas','jornaleiro em banca de jornal vendedores em bancas quiosques e barracas vendedor de jornais e revistas'),
  ('524215','Vendedor  permissionário','5242','Vendedores em bancas, quiosques e barracas','vendedor permissionario vendedores em bancas quiosques e barracas camelo permissionario em ponto fixo'),
  ('524305','Vendedor ambulante','5243','Vendedores ambulantes','vendedor ambulante vendedores ambulantes ambulante baleiro ambulante camelo comercio ambulante doceiro comercio ambulante garrafeiro comercio ambulante jornaleiro ambulante leiteiro comercio ambulante sorveteiro comercio ambulante vendedor de cachorro quente'),
  ('524310','Pipoqueiro ambulante','5243','Vendedores ambulantes','pipoqueiro ambulante vendedores ambulantes vendedor de pipocas ambulante'),
  ('524315','Baiana de acarajé','5243','Vendedores ambulantes','baiana de acaraje vendedores ambulantes'),
  ('911105','Mecânico de manutenção de bomba injetora (exceto de veículos automotores)','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de bomba injetora exceto de veiculos automotores mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao mecanico de bomba injetora exceto de veiculos automotores mecanico de bombas diesel exceto de veiculos automotores');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('911110','Mecânico de manutenção de bombas','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de bombas mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao mecanico de bombas hidraulicas mecanico de manutencao de bombas centrifugas mecanico de manutencao de bombas hidraulicas mecanico reparador de bombas hidraulicas'),
  ('911115','Mecânico de manutenção de compressores de ar','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de compressores de ar mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao'),
  ('911120','Mecânico de manutenção de motores diesel (exceto de veículos automotores)','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de motores diesel exceto de veiculos automotores mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao afinador de motores diesel exceto de veiculos automotores auxiliar de mecanico diesel exceto de veiculos automotores inspetor de manutencao de motores diesel exceto de veiculos automotores mecanico de afinacao de motores diesel exceto de veiculos automotores mecanico de regulagem de motores diesel exceto de veiculos automotores mecanico diesel exceto de veiculos automotores'),
  ('911125','Mecânico de manutenção de redutores','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de redutores mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao mecanico de manutencao de transmissao'),
  ('911135','Mecânico de manutenção de turbocompressores','9111','Mecânicos de manutenção de bombas, motores, compressores e equipamentos de transmissão','mecanico de manutencao de turbocompressores mecanicos de manutencao de bombas motores compressores e equipamentos de transmissao'),
  ('911205','Mecânico de manutenção e instalação de aparelhos de climatização e  refrigeração','9112','Mecânicos de manutenção e instalação de aparelhos de  climatização e refrigeração','mecanico de manutencao e instalacao de aparelhos de climatizacao e refrigeracao mecanicos de manutencao e instalacao de aparelhos de climatizacao e refrigeracao auxiliar mecanico de ar condicionado auxiliar mecanico de refrigeracao mecanico de ar condicionado e refrigeracao mecanico de manutencao de aparelhos de refrigeracao mecanico de manutencao de ar condicionado mecanico de manutencao de refrigerador mecanico de maquina de ventilacao meio oficial de mecanico de refrigeracao meio oficial mecanico de ar condicionado'),
  ('911305','Mecânico de manutenção de máquinas, em geral','9113','Mecânicos de manutenção de máquinas industriais','mecanico de manutencao de maquinas em geral mecanicos de manutencao de maquinas industriais ajustador de maquinas de embalagem aprendiz de mecanica de manutencao lider de manutencao mecanica mecanico de caldeiras mecanico de equipamento pneumatico mecanico de equipamentos industriais mecanico de fundicao manutencao mecanico de gerador mecanico de instalacoes industriais manutencao mecanico de laminacao manutencao mecanico de manutencao de bombas de refrigeracao e hidraulicas mecanico de manutencao de equipamentos hidropneumaticos mecanico de manutencao de maquina de calcado mecanico de manutencao de maquina de curtume mecanico de manutencao de maquina de embalagem mecanico de manutencao de maquina de rotular mecanico de manutencao de maquina industrial mecanico de manutencao de maquinas de acondicionar mecanico de manutencao de maquinas de embalagem mecanico de manutencao de maquinas industriais mecanico de manutencao e instalacao eletrica mecanico de manutencao hidraulica mecanico de manutencao maquinas hidraulicas mecanico de maquinas de pasteurizacao mecanico de maquinas operatrizes manutencao mecanico reparador de maquinas mestre de manutencao de equipamento de solda reparador de maquinas'),
  ('911310','Mecânico de manutenção de máquinas gráficas','9113','Mecânicos de manutenção de máquinas industriais','mecanico de manutencao de maquinas graficas mecanicos de manutencao de maquinas industriais mecanico de rotativa industria grafica'),
  ('911315','Mecânico de manutenção de máquinas operatrizes (lavra de madeira)','9113','Mecânicos de manutenção de máquinas industriais','mecanico de manutencao de maquinas operatrizes lavra de madeira mecanicos de manutencao de maquinas industriais'),
  ('911320','Mecânico de manutenção de máquinas têxteis','9113','Mecânicos de manutenção de máquinas industriais','mecanico de manutencao de maquinas texteis mecanicos de manutencao de maquinas industriais mecanico de estamparia maquinas texteis mecanico de malharia maquinas mecanico de manutencao de bobinadeira industria textil mecanico de manutencao de cardas mecanico de manutencao de espuladeira mecanico de manutencao de maquinas de costura mecanico de manutencao de maquinas macaroqueiras mecanico de manutencao de teares mecanico de maquinas de fiacao mecanico de penteadeiras maquinas texteis mecanico de urdideira e engomadeira reformador de pentes maquinas texteis');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('911325','Mecânico de manutenção de máquinas-ferramentas (usinagem de metais)','9113','Mecânicos de manutenção de máquinas industriais','mecanico de manutencao de maquinas ferramentas usinagem de metais mecanicos de manutencao de maquinas industriais mecanico de manutencao de maquinas de fundicao usinagem de metais mecanico de manutencao de maquinas operatrizes mecanico de prensas mecanico de usinagem manutencao'),
  ('913105','Mecânico de manutenção de aparelhos de levantamento','9131','Mecânicos de manutenção de máquinas pesadas e equipamentos agrícolas','mecanico de manutencao de aparelhos de levantamento mecanicos de manutencao de maquinas pesadas e equipamentos agricolas mecanico de estiva mecanico de manutencao de empilhadeiras mecanico de manutencao de guindaste mecanico de manutencao de pontes rolantes mecanico de ponte rolante'),
  ('913115','Mecânico de manutenção de máquinas agrícolas','9131','Mecânicos de manutenção de máquinas pesadas e equipamentos agrícolas','mecanico de manutencao de maquinas agricolas mecanicos de manutencao de maquinas pesadas e equipamentos agricolas mecanico de campo mecanico de manutencao de implementos agricolas mecanico de maquina agricola mecanico de motores agricolas'),
  ('913120','Mecânico de manutenção de máquinas de construção e terraplenagem','9131','Mecânicos de manutenção de máquinas pesadas e equipamentos agrícolas','mecanico de manutencao de maquinas de construcao e terraplenagem mecanicos de manutencao de maquinas pesadas e equipamentos agricolas mecanico de equipamento pesado mecanico de escavadeira mecanico de manutencao de maquinas de construcao civil mecanico de maquinas pesadas manutencao mecanico de perfuratrizes'),
  ('913125','Vulcanizador de correias transportadoras','9131','Mecânicos de manutenção de máquinas pesadas e equipamentos agrícolas','vulcanizador de correias transportadoras mecanicos de manutencao de maquinas pesadas e equipamentos agricolas'),
  ('914205','Mecânico de manutenção de motores e equipamentos navais','9142','Mecânicos de manutenção de motores e equipamentos navais','mecanico de manutencao de motores e equipamentos navais mecanicos de manutencao de motores e equipamentos navais mecanico de manutencao mariner mecanico naval'),
  ('914405','Mecânico de manutenção de automóveis, motocicletas e veículos similares','9144','Mecânicos de manutenção de veículos automotores','mecanico de manutencao de automoveis motocicletas e veiculos similares mecanicos de manutencao de veiculos automotores afinador de motores de automoveis alinhador de direcao alinhador de rodas auxiliar de mecanico de autos encarregado de montagem de caixa diferencial mecanico de amortecedores mecanico de auto em geral mecanico de automovel mecanico de cambio mecanico de chassis mecanico de direcao e freios de automoveis mecanico de freios de automoveis mecanico de injecao eletronica mecanico de instalacao de freios mecanico de manutencao de automoveis mecanico de manutencao de motores a alcool mecanico de motor a gasolina mecanico de motor de explosao mecanico de radiadores mecanico de socorro mecanico de suspensao mecanico de testes de automotores mecanico de veiculos mecanicos de veiculos automotores oficial mecanico de veiculos reparador de veiculos automotores retificador de motores a alcool retificador de motores a diesel retificador de motores a gasolina retificador de motores de automoveis retificador de motores de carros retificador de motores de explosao retificador de motores de veiculos'),
  ('914410','Mecânico de manutenção de empilhadeiras e outros veículos de cargas leves','9144','Mecânicos de manutenção de veículos automotores','mecanico de manutencao de empilhadeiras e outros veiculos de cargas leves mecanicos de manutencao de veiculos automotores mecanico de empilhadeira mecanico de manutencao de maquinas agricolas tratores reparador de empilhadeiras'),
  ('914415','Mecânico de manutenção de motocicletas','9144','Mecânicos de manutenção de veículos automotores','mecanico de manutencao de motocicletas mecanicos de manutencao de veiculos automotores mecanico de motocicletas mecanico de motonetas'),
  ('914420','Mecânico de manutenção de tratores','9144','Mecânicos de manutenção de veículos automotores','mecanico de manutencao de tratores mecanicos de manutencao de veiculos automotores reparador de tratores');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('914425','Mecânico de veículos automotores a diesel (exceto tratores)','9144','Mecânicos de manutenção de veículos automotores','mecanico de veiculos automotores a diesel exceto tratores mecanicos de manutencao de veiculos automotores afinador de motores a diesel mecanico de automoveis e caminhoes mecanico de diesel e eletricidade mecanico de manutencao de caminhao a diesel mecanico de manutencao de onibus mecanico de motor a diesel mecanico eletricista de diesel veiculos automotores'),
  ('915105','Técnico em manutenção de instrumentos de medição e precisão','9151','Técnicos em manutenção e reparação de instrumentos de medição e precisão','tecnico em manutencao de instrumentos de medicao e precisao tecnicos em manutencao e reparacao de instrumentos de medicao e precisao instrumentista de laboratorio manutencao tecnico instrumentista manutencao de instrumentos de medicao e precisao'),
  ('915110','Técnico em manutenção de hidrômetros','9151','Técnicos em manutenção e reparação de instrumentos de medição e precisão','tecnico em manutencao de hidrometros tecnicos em manutencao e reparacao de instrumentos de medicao e precisao'),
  ('915115','Técnico em manutenção de balanças','9151','Técnicos em manutenção e reparação de instrumentos de medição e precisão','tecnico em manutencao de balancas tecnicos em manutencao e reparacao de instrumentos de medicao e precisao'),
  ('915205','Restaurador de instrumentos musicais (exceto cordas arcadas)','9152','Restauradores de instrumentos musicais','restaurador de instrumentos musicais exceto cordas arcadas restauradores de instrumentos musicais'),
  ('915210','Reparador de instrumentos musicais','9152','Restauradores de instrumentos musicais','reparador de instrumentos musicais restauradores de instrumentos musicais afinador de piano tecnico em instrumentos de sopro tecnico em teclado musical'),
  ('915215','Luthier (restauração de cordas arcadas)','9152','Restauradores de instrumentos musicais','luthier restauracao de cordas arcadas restauradores de instrumentos musicais'),
  ('915305','Técnico em manutenção de equipamentos e instrumentos médico-hospitalares','9153','Técnicos em manutenção e reparação de equipamentos biomédicos','tecnico em manutencao de equipamentos e instrumentos medico hospitalares tecnicos em manutencao e reparacao de equipamentos biomedicos'),
  ('915405','Reparador de equipamentos fotográficos','9154','Reparadores de equipamentos fotográficos','reparador de equipamentos fotograficos reparadores de equipamentos fotograficos auxiliar tecnico na reparacao de equipamentos fotograficos mecanico de maquinas fotograficas tecnico em reparacao de equipamentos fotograficos tecnico em reparacao de maquinas fotograficas'),
  ('919110','Lubrificador de veículos automotores (exceto embarcações)','9191','Lubrificadores','lubrificador de veiculos automotores exceto embarcacoes lubrificadores auxiliar de lubrificador de veiculos lubrificador de automoveis lubrificador de maquinas de terraplenagem');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('919115','Lubrificador de embarcações','9191','Lubrificadores','lubrificador de embarcacoes lubrificadores lubrificador naval mecanico de manutencao embarcacoes mecanico lubrificador embarcacoes'),
  ('919205','Mecânico de manutenção de máquinas cortadoras de grama, roçadeiras, motosserras e similares','9192','Trabalhadores de manutenção de roçadeiras, motoserras e similares','mecanico de manutencao de maquinas cortadoras de grama rocadeiras motosserras e similares trabalhadores de manutencao de rocadeiras motoserras e similares mecanico mecanico de manutencao de rocadeiras motosserras e similares mecanico de motosserra tecnico de maquinas a explosao'),
  ('919305','Mecânico de manutenção de aparelhos esportivos e de ginástica','9193','Mecânicos de manutenção de bicicletas e equipamentos esportivos e de ginástica','mecanico de manutencao de aparelhos esportivos e de ginastica mecanicos de manutencao de bicicletas e equipamentos esportivos e de ginastica'),
  ('919310','Mecânico de manutenção de bicicletas e veículos similares','9193','Mecânicos de manutenção de bicicletas e equipamentos esportivos e de ginástica','mecanico de manutencao de bicicletas e veiculos similares mecanicos de manutencao de bicicletas e equipamentos esportivos e de ginastica mecanico de bicicletas mecanico de manutencao de bicicletas reparador de bicicletas'),
  ('919315','Montador de bicicletas','9193','Mecânicos de manutenção de bicicletas e equipamentos esportivos e de ginástica','montador de bicicletas mecanicos de manutencao de bicicletas e equipamentos esportivos e de ginastica'),
  ('951105','Eletricista de manutenção eletroeletrônica','9511','Eletricistas de manutenção eletroeletrônica','eletricista de manutencao eletroeletronica eletricistas de manutencao eletroeletronica eletricista eletricista de manutencao em geral eletricista de manutencao industrial'),
  ('951305','Instalador de sistemas eletroeletrônicos de segurança','9513','Instaladores e mantenedores de sistemas eletroeletrônicos de segurança','instalador de sistemas eletroeletronicos de seguranca instaladores e mantenedores de sistemas eletroeletronicos de seguranca instalador de alarme instalador de alarmes residenciais montador de sistemas eletroeletronicos de seguranca'),
  ('951310','Mantenedor de sistemas eletroeletrônicos de segurança','9513','Instaladores e mantenedores de sistemas eletroeletrônicos de segurança','mantenedor de sistemas eletroeletronicos de seguranca instaladores e mantenedores de sistemas eletroeletronicos de seguranca rastreador de satelite'),
  ('951315','Monitor de sistemas eletrônicos de segurança interno','9513','Instaladores e mantenedores de sistemas eletroeletrônicos de segurança','monitor de sistemas eletronicos de seguranca interno instaladores e mantenedores de sistemas eletroeletronicos de seguranca monitor interno de alarmes'),
  ('951320','Monitor de sistemas eletrônicos de segurança externo','9513','Instaladores e mantenedores de sistemas eletroeletrônicos de segurança','monitor de sistemas eletronicos de seguranca externo instaladores e mantenedores de sistemas eletroeletronicos de seguranca agente de vistoria de alarmes monitor externo de alarmes vistoriador de alarmes');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('954105','Eletromecânico de manutenção de elevadores','9541','Instaladores e mantenedores eletromecânicos de elevadores, escadas e portas automáticas','eletromecanico de manutencao de elevadores instaladores e mantenedores eletromecanicos de elevadores escadas e portas automaticas'),
  ('954110','Eletromecânico de manutenção de escadas rolantes','9541','Instaladores e mantenedores eletromecânicos de elevadores, escadas e portas automáticas','eletromecanico de manutencao de escadas rolantes instaladores e mantenedores eletromecanicos de elevadores escadas e portas automaticas'),
  ('954115','Eletromecânico de manutenção de portas automáticas','9541','Instaladores e mantenedores eletromecânicos de elevadores, escadas e portas automáticas','eletromecanico de manutencao de portas automaticas instaladores e mantenedores eletromecanicos de elevadores escadas e portas automaticas'),
  ('954120','Mecânico de manutenção de instalações mecânicas de edifícios','9541','Instaladores e mantenedores eletromecânicos de elevadores, escadas e portas automáticas','mecanico de manutencao de instalacoes mecanicas de edificios instaladores e mantenedores eletromecanicos de elevadores escadas e portas automaticas mecanico de manutencao equipamento de edificios'),
  ('954125','Operador eletromecânico','9541','Instaladores e mantenedores eletromecânicos de elevadores, escadas e portas automáticas','operador eletromecanico instaladores e mantenedores eletromecanicos de elevadores escadas e portas automaticas mecanico de manutencao e eletricista operador de equipamentos eletricos operador de manutencao eletromecanica'),
  ('954205','Reparador de aparelhos eletrodomésticos (exceto imagem e som)','9542','Reparadores de aparelhos eletrodomésticos','reparador de aparelhos eletrodomesticos exceto imagem e som reparadores de aparelhos eletrodomesticos mecanico de aparelhos domesticos mecanico de fogao mecanico de lavadora e secadora mecanico de refrigeracao domestica'),
  ('954210','Reparador de rádio, tv e som','9542','Reparadores de aparelhos eletrodomésticos','reparador de radio tv e som reparadores de aparelhos eletrodomesticos antenista consertador de radio eletrotecnico reparador de aparelhos de som radiotecnico tecnico de radio reparo tecnico de televisao'),
  ('954305','Reparador de equipamentos de escritório','9543','Reparadores de equipamentos de escritório','reparador de equipamentos de escritorio reparadores de equipamentos de escritorio mecanico de maquinas de escrever mecanico de maquinas de escrever e calcular mecanografo mecanico de maquina de escrever tecnico de calculadora eletronica tecnico de copiadora tecnico de impressora matricial tecnico de maquina autenticadora tecnico de maquina de escrever eletrica e manual tecnico de maquina de escrever eletronica tecnico de maquinas eletronicas'),
  ('991105','Conservador de via permanente (trilhos)','9911','Conservadores de vias permanentes (trilhos)','conservador de via permanente trilhos conservadores de vias permanentes trilhos auxiliar de manutencao de linha ferrea trabalhador de linha ferrea'),
  ('991110','Inspetor de via permanente (trilhos)','9911','Conservadores de vias permanentes (trilhos)','inspetor de via permanente trilhos conservadores de vias permanentes trilhos');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('991115','Operador de máquinas especiais em conservação de via permanente (trilhos)','9911','Conservadores de vias permanentes (trilhos)','operador de maquinas especiais em conservacao de via permanente trilhos conservadores de vias permanentes trilhos operador de maquinas e veiculos especiais na conservacao de vias permanentes trilhos operador de veiculos especiais na conservacao de vias permanentes trilhos'),
  ('991120','Soldador aluminotérmico em conservação de trilhos','9911','Conservadores de vias permanentes (trilhos)','soldador aluminotermico em conservacao de trilhos conservadores de vias permanentes trilhos'),
  ('991205','Mantenedor de equipamentos de parques de diversões e similares','9912','Mantenedores de equipamentos de parques de diversões e similares','mantenedor de equipamentos de parques de diversoes e similares mantenedores de equipamentos de parques de diversoes e similares eletricista de manutencao de parques de diversoes eletronico de manutencao de parques de diversoes mecanico de manutencao de parques de diversoes'),
  ('991305','Funileiro de veículos (reparação)','9913','Reparadores de carrocerias de veículos','funileiro de veiculos reparacao reparadores de carrocerias de veiculos chapista de veiculos funileiro de automoveis reparacao lanterneiro de automoveis reparacao latoeiro de veiculos reparacao soldador de veiculos'),
  ('991310','Montador de veículos (reparação)','9913','Reparadores de carrocerias de veículos','montador de veiculos reparacao reparadores de carrocerias de veiculos cabineiro de veiculos capoteiro tapeceiro de veiculos'),
  ('991315','Pintor de veículos (reparação)','9913','Reparadores de carrocerias de veículos','pintor de veiculos reparacao reparadores de carrocerias de veiculos'),
  ('992105','Alinhador de pneus','9921','Trabalhadores elementares de serviços de manutenção veicular','alinhador de pneus trabalhadores elementares de servicos de manutencao veicular'),
  ('992110','Balanceador','9921','Trabalhadores elementares de serviços de manutenção veicular','balanceador trabalhadores elementares de servicos de manutencao veicular'),
  ('992115','Borracheiro','9921','Trabalhadores elementares de serviços de manutenção veicular','borracheiro trabalhadores elementares de servicos de manutencao veicular borracheiro auxiliar consertador de pneus emendador de camaras de ar montador de pneus'),
  ('992120','Lavador de peças','9921','Trabalhadores elementares de serviços de manutenção veicular','lavador de pecas trabalhadores elementares de servicos de manutencao veicular');

INSERT OR IGNORE INTO "ServiceProfession"
  ("cboCode","title","familyCode","familyName","searchText")
VALUES
  ('992205','Encarregado geral de operações de conservação de vias permanentes (exceto trilhos)','9922','Trabalhadores operacionais de conservação de vias permanentes (exceto trilhos)','encarregado geral de operacoes de conservacao de vias permanentes exceto trilhos trabalhadores operacionais de conservacao de vias permanentes exceto trilhos'),
  ('992210','Encarregado de equipe de conservação de vias permanentes (exceto trilhos)','9922','Trabalhadores operacionais de conservação de vias permanentes (exceto trilhos)','encarregado de equipe de conservacao de vias permanentes exceto trilhos trabalhadores operacionais de conservacao de vias permanentes exceto trilhos'),
  ('992215','Operador de ceifadeira na conservação de vias permanentes','9922','Trabalhadores operacionais de conservação de vias permanentes (exceto trilhos)','operador de ceifadeira na conservacao de vias permanentes trabalhadores operacionais de conservacao de vias permanentes exceto trilhos'),
  ('992220','Pedreiro de conservação de vias permanentes (exceto trilhos)','9922','Trabalhadores operacionais de conservação de vias permanentes (exceto trilhos)','pedreiro de conservacao de vias permanentes exceto trilhos trabalhadores operacionais de conservacao de vias permanentes exceto trilhos'),
  ('992225','Auxiliar geral de conservação de vias permanentes (exceto trilhos)','9922','Trabalhadores operacionais de conservação de vias permanentes (exceto trilhos)','auxiliar geral de conservacao de vias permanentes exceto trilhos trabalhadores operacionais de conservacao de vias permanentes exceto trilhos asfaltador na conservacao de vias permanentes exceto trilhos auxiliar de jardinagem na conservacao de vias permanentes buerista na conservacao de vias permanentes podador de arvores na conservacao de vias permanentes servente de pedreiro na conservacao de vias permanentes exceto trilhos servente de servicos gerais na conservacao de vias permanentes exceto trilhos varredor na conservacao de vias permanentes exceto trilhos');


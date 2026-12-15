CREATE TABLE IF NOT EXISTS "ServiceOffering" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "professionCode" TEXT NOT NULL
    REFERENCES "ServiceProfession"("cboCode") ON DELETE RESTRICT,
  "title" TEXT NOT NULL,
  "searchText" TEXT NOT NULL,
  "sortOrder" INTEGER NOT NULL DEFAULT 0,
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0,1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("professionCode","title")
);

CREATE INDEX IF NOT EXISTS "ServiceOffering_active_profession_order_idx"
  ON "ServiceOffering"("active","professionCode","sortOrder","title");

ALTER TABLE "StoreServiceRequest"
  ADD COLUMN "serviceOfferingId" TEXT
  REFERENCES "ServiceOffering"("id") ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS "StoreServiceRequest_offering_created_idx"
  ON "StoreServiceRequest"("serviceOfferingId","createdAt");

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('moto-revisao-preventiva','914415','Revisão preventiva de motocicleta','revisao preventiva motocicleta moto revisao geral',1),
  ('moto-troca-oleo-filtro','914415','Troca de óleo e filtro da motocicleta','troca oleo filtro motocicleta moto troca de oleo',2),
  ('moto-revisao-freios','914415','Revisão dos freios da motocicleta','revisao freios motocicleta moto pastilhas sapatas',3),
  ('moto-troca-pneus-camaras','914415','Troca de pneus e câmaras de moto','troca pneus camaras motocicleta moto',4),
  ('moto-ajuste-corrente-relacao','914415','Ajuste da corrente e relação da moto','ajuste corrente relacao motocicleta moto transmissao',5),
  ('moto-sistema-eletrico','914415','Reparo do sistema elétrico da moto','reparo sistema eletrico motocicleta moto bateria',6),
  ('moto-partida-eletrica','914415','Reparo da partida elétrica da moto','reparo partida eletrica motocicleta moto motor de arranque',7),
  ('moto-injecao-carburador','914415','Limpeza da injeção ou carburador da moto','limpeza injecao carburador motocicleta moto',8),
  ('moto-reparo-suspensao','914415','Reparo da suspensão da motocicleta','reparo suspensao motocicleta moto amortecedor',9),
  ('moto-diagnostico-motor','914415','Diagnóstico de falhas no motor da moto','diagnostico falhas motor motocicleta moto',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('auto-revisao-preventiva','914405','Revisão preventiva de automóvel','revisao preventiva automovel carro veiculo',1),
  ('auto-troca-oleo-filtro','914405','Troca de óleo e filtros do carro','troca oleo filtros automovel carro',2),
  ('auto-revisao-freios','914405','Revisão e reparo dos freios do carro','revisao reparo freios automovel carro',3),
  ('auto-reparo-suspensao','914405','Reparo da suspensão do automóvel','reparo suspensao automovel carro amortecedor',4),
  ('auto-diagnostico-motor','914405','Diagnóstico de falhas no motor do carro','diagnostico falhas motor automovel carro',5),
  ('auto-bateria-alternador','914405','Teste e reparo de bateria e alternador','teste reparo bateria alternador automovel carro',6),
  ('auto-sistema-arrefecimento','914405','Reparo do sistema de arrefecimento','reparo sistema arrefecimento radiador automovel carro',7),
  ('auto-reparo-embreagem','914405','Reparo da embreagem do automóvel','reparo embreagem automovel carro',8),
  ('auto-injecao-eletronica','914405','Diagnóstico da injeção eletrônica','diagnostico injecao eletronica automovel carro',9),
  ('auto-inspecao-compra','914405','Inspeção mecânica antes da compra','inspecao mecanica compra automovel carro avaliacao',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('pedreiro-construcao-parede','715210','Construção de parede de alvenaria','construcao parede alvenaria tijolo bloco pedreiro',1),
  ('pedreiro-reparo-alvenaria','715210','Reparo de parede e alvenaria','reparo parede alvenaria trinca buraco pedreiro',2),
  ('pedreiro-reboco-emboço','715210','Reboco e emboço de paredes','reboco emboço paredes acabamento pedreiro',3),
  ('pedreiro-contrapiso','715210','Execução de contrapiso','execucao contrapiso piso nivelamento pedreiro',4),
  ('pedreiro-assentamento-ceramica','715210','Assentamento de piso e revestimento','assentamento piso revestimento ceramica pedreiro',5),
  ('pedreiro-reforma-banheiro','715210','Pequena reforma de banheiro','reforma banheiro alvenaria pedreiro',6),
  ('pedreiro-demolicao-parede','715210','Demolição de parede não estrutural','demolicao parede nao estrutural pedreiro',7),
  ('pedreiro-concretagem','715210','Concretagem de piso ou calçada','concretagem piso calcada concreto pedreiro',8),
  ('pedreiro-reparo-trinca','715210','Tratamento de trincas e fissuras','tratamento trincas fissuras parede pedreiro',9),
  ('pedreiro-impermeabilizacao','715210','Impermeabilização de parede ou piso','impermeabilizacao parede piso umidade pedreiro',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('eletricista-instalacao-residencial','715615','Instalação elétrica residencial','instalacao eletrica residencial eletricista fiação',1),
  ('eletricista-troca-fiacao','715615','Troca de fiação elétrica','troca fiacao eletrica residencial eletricista',2),
  ('eletricista-diagnostico-curto','715615','Diagnóstico de curto-circuito','diagnostico curto circuito eletricista falha',3),
  ('eletricista-tomadas-interruptores','715615','Instalação de tomadas e interruptores','instalacao tomadas interruptores eletricista',4),
  ('eletricista-luminarias','715615','Instalação de luminárias e lustres','instalacao luminarias lustres lampadas eletricista',5),
  ('eletricista-quadro-disjuntores','715615','Instalação ou reparo de quadro de disjuntores','instalacao reparo quadro disjuntores eletricista',6),
  ('eletricista-chuveiro','715615','Instalação de chuveiro elétrico','instalacao chuveiro eletrico eletricista',7),
  ('eletricista-ventilador-teto','715615','Instalação de ventilador de teto','instalacao ventilador teto eletricista',8),
  ('eletricista-aterramento','715615','Instalação de aterramento elétrico','instalacao aterramento eletrico eletricista',9),
  ('eletricista-padrao-entrada','715615','Reparo do padrão de entrada de energia','reparo padrao entrada energia eletricista',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('camera-instalacao-cftv','951305','Instalação de câmeras de segurança','instalacao cameras seguranca cftv instalador camera',1),
  ('camera-configuracao-dvr-nvr','951305','Configuração de DVR ou NVR','configuracao dvr nvr cameras seguranca gravador',2),
  ('camera-acesso-remoto','951305','Configuração de acesso remoto às câmeras','configuracao acesso remoto cameras celular seguranca',3),
  ('camera-cabeamento','951305','Instalação de cabeamento para câmeras','instalacao cabeamento cameras seguranca cftv',4),
  ('camera-reparo-sistema','951305','Reparo de câmeras e sistema de segurança','reparo cameras sistema seguranca cftv',5),
  ('camera-ajuste-imagem','951305','Ajuste de imagem e posicionamento de câmera','ajuste imagem posicionamento camera seguranca',6),
  ('camera-instalacao-alarme','951305','Instalação de alarme residencial','instalacao alarme residencial sistema seguranca',7),
  ('camera-deteccao-movimento','951305','Configuração de detecção de movimento','configuracao deteccao movimento cameras alarme',8),
  ('camera-videoporteiro','951305','Instalação de vídeo porteiro','instalacao video porteiro interfone camera',9),
  ('camera-manutencao-cftv','951305','Manutenção e expansão de sistema CFTV','manutencao expansao sistema cftv cameras seguranca',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('portao-motor-automatico','724440','Instalação de motor para portão automático','instalacao motor portao automatico eletrico tecnico serralheiro',1),
  ('portao-automatizar-manual','724440','Automatização de portão manual','automatizacao portao manual motor eletrico tecnico serralheiro',2),
  ('portao-reparo-deslizante','724440','Reparo de portão automático deslizante','reparo portao automatico deslizante correr tecnico serralheiro',3),
  ('portao-reparo-basculante','724440','Reparo de portão automático basculante','reparo portao automatico basculante tecnico serralheiro',4),
  ('portao-controle-remoto','724440','Programação de controle remoto de portão','programacao controle remoto portao automatico tecnico serralheiro',5),
  ('portao-placa-eletronica','724440','Reparo da placa eletrônica do portão','reparo placa eletronica portao automatico tecnico serralheiro',6),
  ('portao-fim-curso','724440','Ajuste de fim de curso do portão','ajuste fim curso portao automatico tecnico serralheiro',7),
  ('portao-fotocelula','724440','Instalação de sensor e fotocélula','instalacao sensor fotocelula portao automatico tecnico serralheiro',8),
  ('portao-alinhamento','724440','Alinhamento e lubrificação de portão','alinhamento lubrificacao portao automatico tecnico serralheiro',9),
  ('portao-manutencao-motor','724440','Manutenção de motor de portão','manutencao motor portao automatico tecnico serralheiro',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('encanador-reparo-vazamento','724110','Reparo de vazamento hidráulico','reparo vazamento hidraulico encanador',1),
  ('encanador-desentupimento','724110','Desentupimento de pia ou ralo','desentupimento pia ralo cano encanador',2),
  ('encanador-instalacao-torneira','724110','Instalação de torneira','instalacao torneira cozinha banheiro encanador',3),
  ('encanador-instalacao-pia','724110','Instalação de pia e cuba','instalacao pia cuba encanador',4),
  ('encanador-instalacao-vaso','724110','Instalação ou troca de vaso sanitário','instalacao troca vaso sanitario encanador',5),
  ('encanador-chuveiro','724110','Instalação hidráulica de chuveiro','instalacao hidraulica chuveiro encanador',6),
  ('encanador-caixa-agua','724110','Instalação de caixa-d’água','instalacao caixa agua encanador',7),
  ('encanador-valvulas-registros','724110','Troca de válvulas e registros','troca valvulas registros hidraulica encanador',8),
  ('encanador-localizar-vazamento','724110','Localização de vazamento escondido','localizacao vazamento escondido parede encanador',9),
  ('encanador-filtro-agua','724110','Instalação de filtro de água','instalacao filtro agua encanador',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('refrigeracao-instalacao-split','911205','Instalação de ar-condicionado split','instalacao ar condicionado split instalar ar condicionado climatizacao instalacao arcodincinado',1),
  ('refrigeracao-limpeza-split','911205','Limpeza e higienização de ar-condicionado','limpeza higienizacao ar condicionado climatizacao',2),
  ('refrigeracao-manutencao-preventiva','911205','Manutenção preventiva de ar-condicionado','manutencao preventiva ar condicionado refrigeracao',3),
  ('refrigeracao-diagnostico-sem-gelar','911205','Diagnóstico de ar-condicionado que não gela','diagnostico ar condicionado nao gela refrigeracao',4),
  ('refrigeracao-reparo-vazamento-gas','911205','Reparo de vazamento de gás refrigerante','reparo vazamento gas refrigerante ar condicionado',5),
  ('refrigeracao-desobstrucao-dreno','911205','Limpeza e desobstrução do dreno','limpeza desobstrucao dreno ar condicionado',6),
  ('refrigeracao-reparo-refrigerador','911205','Reparo de geladeira ou refrigerador','reparo geladeira refrigerador refrigeracao',7),
  ('refrigeracao-reparo-freezer','911205','Reparo de freezer','reparo freezer refrigeracao',8),
  ('refrigeracao-remocao-reinstalacao','911205','Remoção e reinstalação de ar-condicionado','remocao reinstalacao ar condicionado mudanca',9),
  ('refrigeracao-reparo-termostato','911205','Reparo de termostato e controle de temperatura','reparo termostato controle temperatura refrigeracao',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('carpinteiro-moveis-planejados','715505','Montagem de móveis planejados','montagem moveis planejados carpinteiro madeira',1),
  ('carpinteiro-porta-batente','715505','Instalação de porta e batente','instalacao porta batente carpinteiro madeira',2),
  ('carpinteiro-reparo-porta','715505','Reparo de porta de madeira','reparo porta madeira carpinteiro',3),
  ('carpinteiro-prateleiras','715505','Instalação de prateleiras de madeira','instalacao prateleiras madeira carpinteiro',4),
  ('carpinteiro-montagem-moveis','715505','Montagem e reparo de móveis','montagem reparo moveis carpinteiro',5),
  ('carpinteiro-dobradicas-corredicas','715505','Troca de dobradiças e corrediças','troca dobradicas corredicas armario carpinteiro',6),
  ('carpinteiro-deck-madeira','715505','Construção ou reparo de deck de madeira','construcao reparo deck madeira carpinteiro',7),
  ('carpinteiro-estrutura-telhado','715505','Reparo de estrutura de telhado de madeira','reparo estrutura telhado madeira carpinteiro',8),
  ('carpinteiro-janela-madeira','715505','Reparo de janela de madeira','reparo janela madeira carpinteiro',9),
  ('carpinteiro-armario-cozinha','715505','Instalação ou ajuste de armário de cozinha','instalacao ajuste armario cozinha carpinteiro',10);

INSERT OR IGNORE INTO "ServiceOffering"
  ("id","professionCode","title","searchText","sortOrder")
VALUES
  ('pintor-pintura-interna','716610','Pintura de paredes internas','pintura paredes internas pintor residencial',1),
  ('pintor-pintura-externa','716610','Pintura de fachada e área externa','pintura fachada area externa pintor',2),
  ('pintor-preparacao-paredes','716610','Preparação e massa corrida em paredes','preparacao massa corrida paredes pintor',3),
  ('pintor-pintura-portas-janelas','716610','Pintura de portas e janelas','pintura portas janelas madeira pintor',4),
  ('pintor-pintura-teto','716610','Pintura de teto e forro','pintura teto forro pintor',5),
  ('pintor-textura-parede','716610','Aplicação de textura em parede','aplicacao textura parede pintor',6),
  ('pintor-reparo-trincas','716610','Reparo de trincas antes da pintura','reparo trincas fissuras pintura parede pintor',7),
  ('pintor-pintura-grade','716610','Pintura de grades e portões','pintura grades portoes metal pintor',8),
  ('pintor-pintura-comodo','716610','Pintura completa de cômodo','pintura completa comodo quarto sala pintor',9),
  ('pintor-retoque','716610','Retoque e renovação de pintura','retoque renovacao pintura parede pintor',10);

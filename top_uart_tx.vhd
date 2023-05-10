----------------------------------------------------------------------------
-- Auteur(s)        : Leila Panchbhaya
--
-- Projet           : UART_AXI
--
-- Date de creation : 24/11/2014
--
-- Description      : Partie emission de l'UART avec FIFO
--
----------------------------------------------------------------------------
-- Copyright (c) 2014 par ELSYS Design Group
-- Tous les droits sont reserves. Toute reproduction totale ou partielle est
-- interdite sans le consentement ecrit du proprietaire des droits d'auteur.
----------------------------------------------------------------------------

---------------------------------------------------------------------------
-- DECLARATION DES LIBRAIRIES
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.pkg_tools.all;

---------------------------------------------------------------------------
-- DECLARATION DE L'ENTITE
---------------------------------------------------------------------------
entity TOP_UART_TX is
   generic (
      G_FIFO_BRAM          : string  := "XILINX";                                        -- XILINX ou ALTERA
      G_FIFO_DEPTH         : natural := 32;                                              -- Taille de la FIFO (2^X=DEPTH) avec X entier
      G_FIFO_THRESHOLD     : natural := 16                                               -- Seuil detection adresse basse
   );
   port (
      RESET                : in  std_logic;                                              -- Reset asynchrone
      CLOCK                : in  std_logic;                                              -- Horloge systeme

      -- Configuration interface
      ENABLE_UART_TX       : in  std_logic;                                              -- UART Enable
      CONF_SIZE_TX         : in  std_logic_vector(1 downto 0);                           -- Taille donnees       : 00 = 5 bits,      01 = 6 bits,      10 = 7 bits,    11 = 8 bits
      CONF_PARITY_TX       : in  std_logic_vector(1 downto 0);                           -- Parite               : 00 = pas de parite,   01 = paire,        10 = impaire
      CONF_STOP_TX         : in  std_logic;                                              -- Nombre de bits stops : 0 = 1 bit stop,  1 = 2 bits stop
      SPEED_UART_TX        : in  std_logic_vector(15 downto 0);                          -- Coefficient  pour le calcul de la vitesse (parmi celles disponibles)

      --Command FIFO
      DATA_IN_FIFO         : in  std_logic_vector(7 downto 0);                           -- Caractere a envoyer (FIFO data)
      DATA_WR              : in  std_logic;                                              -- Commande d'ecriture de la FIFO
      ENABLE_SEND          : in  std_logic;                                              -- Commande de d'envoi des donnees a travers l'UART(TX)

      CLEAR_FIFO           : in  std_logic;                                              -- RAZ de la FIFO
      ACK_IRQ              : in  std_logic;                                              -- Acquitement de l'interruption

      FIFO_FULL            : out std_logic;                                              -- FIFO pleine
      FIFO_EMPTY           : out std_logic;                                              -- FIFO vide
      FIFO_IRQ             : out std_logic;                                              -- Interruption FIFO
      FIFO_LEVEL           : out std_logic_vector(log2(G_FIFO_DEPTH)-1 downto 0);        -- Nombre de donnees presentent dans la FIFO

      -- Sorties
      DOUT_UART_TX         : out std_logic;
      BUSY                 : out std_logic                                               -- Emission en cours
   );
end entity TOP_UART_TX;


---------------------------------------------------------------------------
-- DECLARATION DE L'ARCHITECTURE
---------------------------------------------------------------------------
architecture ARCH_TOP_UART_TX of TOP_UART_TX is

---------------------------------------------------------------------------
-- DECLARATION DES COMPOSANTS
---------------------------------------------------------------------------
component FIFO_SC is
   generic (
      G_DWIDTH                : integer := 8;                                 -- Data bus fifo length
      G_AWIDTH                : integer := 8;                                 -- Address bus fifo length
      G_THRESHOLD_HIGH        : integer := 2**8;                              -- high threshold
      G_THRESHOLD_LOW         : integer := 0                                  -- low threshold
   );
   port (
      CLK                     : in  std_logic;
      RST_N                   : in  std_logic;

      -- Writing port
      WR_DATA                 : in  std_logic_vector(G_DWIDTH-1 downto 0);    -- Data write bus
      WR_DATA_EN              : in  std_logic;                                -- Write command

      -- Reading port
      RD_DATA                 : out std_logic_vector(G_DWIDTH-1 downto 0);    -- Data read bus
      RD_DATA_EN              : in  std_logic;                                -- Read command
      RD_DATA_VLD             : out std_logic;                                -- Data valid

      -- Command port
      CMD_FLUSH               : in  std_logic;                                -- fifo flush

      -- Status port
      STATUS_THRESHOLD_HIGH   : out std_logic;                                -- threshold high reached flag
      STATUS_THRESHOLD_LOW    : out std_logic;                                -- threshold low reached flag
      STATUS_FULL             : out std_logic;                                -- full fifo flag
      STATUS_EMPTY            : out std_logic;                                -- empty fifo flag
      STATUS_LEVEL            : out std_logic_vector(G_AWIDTH-1 downto 0)     -- Niveau de remplissage de la FIFO
   );
end component FIFO_SC;


component UART_TX is
   port (
      RESET         : in  std_logic;                                                      -- Reset asynchrone
      CLOCK         : in  std_logic;                                                      -- Hormoge systeme

      -- UART Interface
      UART_CLK_1X   : in  std_logic;                                                      -- UART clock (1x baudrate)
      DOUT_TX       : out std_logic;                                                      -- Sortie série

      -- Configuration interface
      ENABLE        : in  std_logic;                                                      -- UART Enable
      CONF_SIZE     : in  std_logic_vector(1 downto 0);                                   -- taille des donnees   : 00 = 5 bits,      01 = 6 bits,      10 = 7 bits,    11 = 8 bits
      CONF_PARITY   : in  std_logic_vector(1 downto 0);                                   -- Parite               : 00 = pas de parite,   01 = paire,        10 = impaire
      CONF_STOP     : in  std_logic;                                                      -- Nombre de bits stops : 0 = 1 bit stop,  1 = 2 bits stop

      -- Command interface
      DATA_READY    : in  std_logic;                                                      -- Caractere pret a etre envoye (FIFO Empty flag)
      UART_READY    : out std_logic;                                                      -- Caractere latched (FIFO read enable)
      DATA          : in  std_logic_vector(7 downto 0);                                   -- Caractere a envoyer (FIFO data)
      BUSY          : out std_logic                                                       -- Emission en cours
      );
end component UART_TX;


---------------------------------------------------------------------------
-- DECLARATION DES SIGNAUX
---------------------------------------------------------------------------
signal reset_n             : std_logic;
signal fifo_data_rd_tx     : std_logic;
signal lecture_done        : std_logic;
signal fifo_data_out_tx    : std_logic_vector(7 downto 0);
signal fifo_data_vld_tx    : std_logic;
signal fifo_empty_tx       : std_logic;
signal fifo_empty_tx_d     : std_logic;
signal fifo_full_tx        : std_logic;
signal fifo_threshold      : std_logic;
signal uart_ready_tx       : std_logic;
signal uart_busy           : std_logic;
signal data_ready          : std_logic;
signal uart_clk_1x         : std_logic;
signal cnt_uart_clk_1x     : std_logic_vector(19 downto 0);

-- Configuration
signal new_conf_size       : std_logic_vector(1 downto 0);
signal new_conf_parity     : std_logic_vector(1 downto 0);
signal new_conf_stop       : std_logic;
signal speed_uart          : std_logic_vector(15 downto 0);
signal speed_uart_x16      : std_logic_vector(19 downto 0);


---------------------------------------------------------------------------
-- DEBUG
---------------------------------------------------------------------------
--attribute mark_debug : string;
--attribute dont_touch : string;
--attribute mark_debug of DATA_IN_FIFO   : signal is "true";
--attribute dont_touch of DATA_IN_FIFO   : signal is "true";
--attribute mark_debug of DATA_WR        : signal is "true";
--attribute dont_touch of DATA_WR        : signal is "true";
--attribute mark_debug of ENABLE_SEND    : signal is "true";
--attribute dont_touch of ENABLE_SEND    : signal is "true";
--attribute mark_debug of BUSY           : signal is "true";
--attribute dont_touch of BUSY           : signal is "true";
--attribute mark_debug of uart_ready_tx  : signal is "true";
--attribute dont_touch of uart_ready_tx  : signal is "true";

---------------------------------------------------------------------------
-- DEBUT DU CODE
---------------------------------------------------------------------------
begin

---------------------------------------------------------------------------
-- Affectation I/O
---------------------------------------------------------------------------
FIFO_FULL   <= fifo_full_tx;
FIFO_EMPTY  <= fifo_empty_tx;
BUSY        <= uart_busy;

---------------------------------------------------------------------------
-- Combinatoire
---------------------------------------------------------------------------
fifo_data_rd_tx   <= ENABLE_SEND and not lecture_done and uart_ready_tx and not fifo_empty_tx;  --lecture dans la FIFO quand UART_TX est pret

---------------------------------------------------------------------------
-- PROCESS     : P_FIFO_DATA_RD
-- Description : Bufferisation de la commande de read pour pulser le signal
---------------------------------------------------------------------------
P_FIFO_DATA_RD : process (RESET, CLOCK)
begin
   if RESET = '1' then
      lecture_done <= '0';
   elsif rising_edge(CLOCK) then
      if fifo_data_rd_tx = '1' then
         lecture_done <= '1';
      elsif uart_busy = '1' then
         lecture_done <= '0';
      end if;
   end if;
end process;

---------------------------------------------------------------------------
-- PROCESS     : P_FIFO_EMPTY
-- Description : Bufferisation du fifo_empty pour etre sur que la derniere
-- donnee a ete traitee
---------------------------------------------------------------------------
P_FIFO_EMPTY : process (RESET, CLOCK)
begin
   if RESET = '1' then
      fifo_empty_tx_d <= '0';
   elsif rising_edge(CLOCK) then
      fifo_empty_tx_d <= fifo_empty_tx;
   end if;
end process;

---------------------------------------------------------------------------
-- PROCESS     : P_DATA_READY
-- Description : Generation du signal data_ready
---------------------------------------------------------------------------
P_DATA_READY : process (RESET, CLOCK)
begin
   if RESET = '1' then
      data_ready <= '0';
   elsif rising_edge(CLOCK) then
      if fifo_data_vld_tx = '1' then
         data_ready <= '1';
      elsif uart_busy = '1' then
         data_ready <= '0';
      end if;
   end if;
end process;

--------------------------------------------------------------------------
-- PROCESS     : P_GEN_CLOCK
-- Description : generation de la clock d'acquisition
--------------------------------------------------------------------------
P_GEN_CLOCK_TX : process (CLOCK, RESET)
begin
   if RESET = '1' then
      cnt_uart_clk_1x <= (others =>'0');
      uart_clk_1x     <= '0';
   elsif (CLOCK'event and CLOCK = '1') then
      if ENABLE_UART_TX = '1' then
         if unsigned(cnt_uart_clk_1x) >= (unsigned(speed_uart_x16)-1) then
            cnt_uart_clk_1x <= (others =>'0');
            uart_clk_1x     <= '1';
         else
            cnt_uart_clk_1x <= std_logic_vector(unsigned(cnt_uart_clk_1x) + 1);
            uart_clk_1x     <= '0';
         end if;
      else
         if uart_ready_tx = '1' then
            cnt_uart_clk_1x <= (others =>'0');
            uart_clk_1x     <= '0';
         end if;
      end if;
   end if;
end process;

speed_uart_x16 <= speed_uart & "0000";

--------------------------------------------------------------------------
-- PROCESS     : P_MODIF_CONFIG
-- Description : changement de configuration
--------------------------------------------------------------------------
P_MODIF_CONFIG : process (CLOCK, RESET)
begin
   if RESET = '1' then
      new_conf_stop     <= '0';     -- 1 bit stop
      new_conf_parity   <= "01";    -- parite paire
      new_conf_size     <= "11";    -- 8 bits de donnees
      speed_uart        <= x"0018"; -- 115200 baud a 44.2368 MHz
   elsif (CLOCK'event and CLOCK = '1') then
      if fifo_empty_tx_d = '1' and uart_busy = '0' then
         new_conf_stop     <= CONF_STOP_TX;
         new_conf_parity   <= CONF_PARITY_TX;
         new_conf_size     <= CONF_SIZE_TX;
         speed_uart        <= SPEED_UART_TX;
      end if;
   end if;
end process;

---------------------------------------------------------------------------
-- Process     : P_IRQ
-- Description : gestion du flag IRQ se postionne a 1 lorsque
--                * La fifo se remplie et qu'elle arrive a G_FIFO_THRESHOLD
---------------------------------------------------------------------------
P_IRQ : process (CLOCK, RESET)
begin
   if RESET = '1' then
      FIFO_IRQ <= '0';
   elsif CLOCK'event and CLOCK = '1' then
      if ACK_IRQ = '1' then
         FIFO_IRQ <= '0';
      elsif fifo_threshold = '1' then
         FIFO_IRQ <= '1';
      end if;
   end if;
end process ;


---------------------------------------------------------------------------
-- INSTANTIATION
---------------------------------------------------------------------------
reset_n <= not(RESET);

---------------------------------------------------------------------------
-- INSTANCE    : INST_FIFO_TX
-- Description : FIFO pour receptionner les donnees recues cote utilisateur
---------------------------------------------------------------------------
INST_FIFO_TX : FIFO_SC
   generic map (
      G_DWIDTH                => 8,
      G_AWIDTH                => log2(G_FIFO_DEPTH),
      G_THRESHOLD_HIGH        => 2**log2(G_FIFO_DEPTH)-G_FIFO_THRESHOLD,
      G_THRESHOLD_LOW         => G_FIFO_THRESHOLD
   )
   port map (
      CLK                     => CLOCK,
      RST_N                   => reset_n,

      -- Writing port
      WR_DATA                 => DATA_IN_FIFO,
      WR_DATA_EN              => DATA_WR,

      -- Reading port
      RD_DATA                 => fifo_data_out_tx,
      RD_DATA_EN              => fifo_data_rd_tx,
      RD_DATA_VLD             => fifo_data_vld_tx,

      -- Command port
      CMD_FLUSH               => CLEAR_FIFO,

      -- Status port
      STATUS_THRESHOLD_HIGH   => open,
      STATUS_THRESHOLD_LOW    => fifo_threshold,
      STATUS_FULL             => fifo_full_tx,
      STATUS_EMPTY            => fifo_empty_tx,
      STATUS_LEVEL            => FIFO_LEVEL
   );


---------------------------------------------------------------------------
-- INSTANCE    : INST_UART_TX
-- Description : partie emission de l'UART
---------------------------------------------------------------------------
INST_UART_TX : UART_TX
   port map (
      RESET             => RESET,
      CLOCK             => CLOCK,
      UART_CLK_1X       => uart_clk_1x,
      DOUT_TX           => DOUT_UART_TX,
      ENABLE            => ENABLE_UART_TX,
      CONF_SIZE         => new_conf_size,
      CONF_PARITY       => new_conf_parity,
      CONF_STOP         => new_conf_stop,
      DATA_READY        => data_ready,
      UART_READY        => uart_ready_tx,
      DATA              => fifo_data_out_tx,
      BUSY              => uart_busy
   );

end architecture ARCH_TOP_UART_TX;
---------------------------------------------------------------------------
-- END OF FILE
---------------------------------------------------------------------------
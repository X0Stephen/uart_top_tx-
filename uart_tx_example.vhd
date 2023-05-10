----------------------------------------------------------------------------
-- Auteur(s)        : Leila Panchbhaya
--
-- Projet           : UART_AXI
--
-- Date de creation : 24/11/2014
--
-- Description      : Partie emission de l'UART
--
----------------------------------------------------------------------------
-- Copyright (c) 2014 par ELSYS Design Group
-- Tous les droits sont reserves. Toute reproduction totale ou partielle est
-- interdite sans le consentement ecrit du proprietaire des droits d'auteur.
----------------------------------------------------------------------------

---------------------------------------------------------------------------
-- DECLARATION DES LIBRAIRIES
---------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use ieee.numeric_std.all;

---------------------------------------------------------------------------
-- DECLARATION DE L'ENTITE
---------------------------------------------------------------------------
entity UART_TX is
   port(
      RESET         : in  std_logic;                           -- Reset asynchrone
      CLOCK         : in  std_logic;                           -- Horloge systeme

      -- UART Interface
      UART_CLK_1X   : in  std_logic;                           -- UART clock (1x baudrate)
      DOUT_TX       : out std_logic;                           -- Sortie série

      -- Configuration interface
      ENABLE        : in  std_logic;                           -- UART Enable (ready to receive data)
      CONF_SIZE     : in  std_logic_vector(1 downto 0);        -- Taille des données   : 00 = 5 bits,      01 = 6 bits,      10 = 7 bits,    11 = 8 bits
      CONF_PARITY   : in  std_logic_vector(1 downto 0);        -- Parite               : 00 = pas de parite,   01 = paire,        10 = impaire
      CONF_STOP     : in  std_logic;                           -- Nombre de bits stops : 0 = 1 bit stop,  1 = 2 bits stops

      -- Command interface
      DATA_READY    : in  std_logic;                           -- Caractere pret a etre envoye (FIFO Empty flag)
      UART_READY    : out std_logic;                           -- UART pret a recevoir une donnee
      DATA          : in  std_logic_vector(7 downto 0);        -- Caractere a envoyer (FIFO data)
      BUSY          : out std_logic                            -- Emission en cours
   );
end entity UART_TX;

---------------------------------------------------------------------------
-- DECLARATION DE L'ARCHITECTURE
---------------------------------------------------------------------------
architecture ARCH_TX of UART_TX is

---------------------------------------------------------------------------
-- DECLARATION DES TYPES
---------------------------------------------------------------------------
type type_fsm is (S_IDLE,                       -- Etat inital
                  S_TX_START,                   -- Envoi du bit start
                  S_TX_DATA,                    -- Envoi des bits de donnee
                  S_TX_PARITY,                  -- Envoi du bit de parite
                  S_TX_STOP);                   -- Envoi du (des) bit(s) stop

---------------------------------------------------------------------------
-- DECLARATION DES SIGNAUX
---------------------------------------------------------------------------
-- FSM
signal current_tx_state : type_fsm;                      -- Pointeur etat actuel
signal next_tx_state    : type_fsm;                      -- Pointeur etat futur

-- CARACTER COUNTER
signal cpt_car          : unsigned(3 downto 0);          -- compteur de donnees recues, sur 4 bits pour differencier le cas ou car_len=111 et la valeur par defaut de cpt_car=(others=>'1')
signal car_len          : unsigned(3 downto 0);          -- nombre de donnees-1 (entre 5 et 8)

-- DATA SHIFT
signal data_shift       : std_logic_vector(7 downto 0);
signal parity_calc      : std_logic;

signal stop_2b          : std_logic;                     -- Compteur 1 bit des bits stop envoyes


---------------------------------------------------------------------------
-- DEBUT DU CODE
---------------------------------------------------------------------------
begin

---------------------------------------------------------------------------
-- PROCESS     : P_COUNT_CAR
-- Description : taille des donnees et compteur caracteres
---------------------------------------------------------------------------
P_COUNT_CAR : process (CLOCK, RESET)
begin
   if RESET = '1' then
      car_len  <= "0100";
      cpt_car  <= (others => '1');
   elsif rising_edge(CLOCK) then
      car_len <= "01" & unsigned(CONF_SIZE);
      if current_tx_state = S_IDLE then
         cpt_car <= (others => '0');
      elsif (current_tx_state = S_TX_DATA and UART_CLK_1X = '1' and cpt_car < car_len) then
         cpt_car <= cpt_car + 1;
      end if;
   end if;
end process;

---------------------------------------------------------------------------
-- PROCESS     : P_SHIFT_CAR
-- Description : data shift
---------------------------------------------------------------------------
P_SHIFT_CAR : process (CLOCK, RESET)
begin
   if RESET = '1' then
      data_shift <= (others => '0');
   elsif rising_edge(CLOCK) then
      if next_tx_state = S_TX_START then
         if DATA_READY = '1' then
            -- 5 bits de donnees
            if CONF_SIZE = "00" then
               data_shift <= "000" & DATA(4 downto 0);
            -- 6 bits de donnees
            elsif CONF_SIZE = "01" then
               data_shift <= "00" & DATA(5 downto 0);
            -- 7 bits de donnees
            elsif CONF_SIZE = "10" then
               data_shift <= "0" & DATA(6 downto 0);
            -- 8 bits de donnees
            else
               data_shift <= DATA(7 downto 0);
            end if;
         end if;
      elsif next_tx_state = S_TX_DATA then
         if UART_CLK_1X = '1' then
            data_shift  <= '0' & data_shift(7 downto 1);
         end if;
      end if;
   end if;
end process ;


---------------------------------------------------------------------------
-- PROCESS     : P_PARITY
-- Description : gestion de la parite
---------------------------------------------------------------------------
P_PARITY : process (CLOCK, RESET)
begin
   if RESET = '1' then
      parity_calc   <= '0';
   elsif rising_edge(CLOCK) then
      if next_tx_state = S_TX_START then
         if UART_CLK_1X = '1' then
            if CONF_PARITY = "01" then
               parity_calc <= '0' xor DATA(0);              -- parity paire
            elsif CONF_PARITY = "10" then
               parity_calc <= '1' xor DATA(0);              -- parity impaire
            end if;
         end if;
      elsif next_tx_state = S_TX_DATA then
         if UART_CLK_1X = '1' then
            parity_calc <= parity_calc xor data_shift(1);   -- parity computation
         end if;
      elsif next_tx_state = S_IDLE then
         parity_calc  <= '0';
      end if;
   end if;
end process ;


---------------------------------------------------------------------------
-- PROCESS     : P_TX
-- Description : Envoi de la trame UART sur le port serie TX
---------------------------------------------------------------------------
P_TX : process (CLOCK, RESET)
begin
   if RESET = '1' then
      DOUT_TX             <= '1';
   elsif rising_edge(CLOCK) then
      case next_tx_state is
         when S_IDLE       => DOUT_TX <= '1';
         when S_TX_START   => DOUT_TX <= '0';
         when S_TX_DATA    => if UART_CLK_1X = '1' then
                                 DOUT_TX <= data_shift(0);
                              end if;
         when S_TX_PARITY  => DOUT_TX <= parity_calc;
         when S_TX_STOP    => DOUT_TX <= '1';
         when others       => null;
      end case;
   end if;
end process ;


---------------------------------------------------------------------------
-- PROCESS     : P_READY
-- Description : gestion de la sortie UART_READY (UART pret a recevoir une donnee) et BUSY
---------------------------------------------------------------------------
P_READY : process (CLOCK, RESET)
begin
   if RESET = '1' then
      UART_READY     <= '0';
      BUSY           <= '1';
   elsif rising_edge(CLOCK) then
      if next_tx_state = S_IDLE then
         UART_READY  <= '1';
         BUSY        <= '0';
      else
         UART_READY  <= '0';
         BUSY        <= '1';
      end if;
   end if;
end process ;

---------------------------------------------------------------------------
-- PROCESS     : P_CNT_STOP
-- Description : gestion du compteur de bit stop
---------------------------------------------------------------------------
P_CNT_STOP : process (CLOCK, RESET)
begin
   if RESET = '1' then
      stop_2b <= '0';
   elsif CLOCK'event and CLOCK = '1' then
      if UART_CLK_1X = '1' then
         if current_tx_state = S_TX_STOP then
            stop_2b <= '1';
         else
            stop_2b <= '0';
         end if;
      end if;
   end if;
end process ;

------------------------------------------------------------------------
-- PROCESS : P_FSM_ASYNCHRO (combinatoire)
-- Description : gestion asynchrone de la machine d'etat
------------------------------------------------------------------------
P_FSM_ASYNCHRO : process (current_tx_state, DATA_READY, cpt_car, car_len, CONF_PARITY, CONF_STOP, UART_CLK_1X, stop_2b)
begin
   case current_tx_state is
      when S_IDLE       => if DATA_READY = '1' and UART_CLK_1X = '1' then
                              next_tx_state <= S_TX_START;
                           else
                              next_tx_state <= S_IDLE;
                           end if;

      when S_TX_START   => if UART_CLK_1X = '1' then
                              next_tx_state <= S_TX_DATA;
                           else
                              next_tx_state <= S_TX_START;
                           end if;

      when S_TX_DATA    => if (cpt_car = car_len)  and (UART_CLK_1X = '1') then
                              if (CONF_PARITY = "00") then
                                 next_tx_state <= S_TX_STOP;
                              else
                                 next_tx_state <= S_TX_PARITY;
                              end if;
                           else
                              next_tx_state <= S_TX_DATA;
                           end if;

      when S_TX_PARITY  => if UART_CLK_1X = '1' then
                              next_tx_state <= S_TX_STOP;
                           else
                              next_tx_state <= S_TX_PARITY;
                           end if;

      when S_TX_STOP    => if (UART_CLK_1X = '1') then
                              if CONF_STOP = '0' or (stop_2b = '1' and CONF_STOP = '1') then
                                 next_tx_state <= S_IDLE;
                              else
                                 next_tx_state <= S_TX_STOP;
                              end if;
                           else
                              next_tx_state <= S_TX_STOP;
                           end if;

      when others       => next_tx_state <= S_IDLE;
   end case;
end process;


------------------------------------------------------------------------
-- PROCESS : P_FSM_SYNCHRO
-- Description : gestion synchrone de la machine d'etat
------------------------------------------------------------------------
P_FSM_SYNCHRO : process (RESET, CLOCK)
begin
   if RESET = '1' then
      current_tx_state <= S_IDLE;
   elsif rising_edge(CLOCK) then
      if ENABLE = '0' then
         if current_tx_state /= S_IDLE then
            current_tx_state <= next_tx_state;
         else
            current_tx_state <= S_IDLE;
         end if;
      else
         current_tx_state <= next_tx_state;
      end if;
   end if;
end process ;

end architecture ;

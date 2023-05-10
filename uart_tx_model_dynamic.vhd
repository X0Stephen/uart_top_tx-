----------------------------------------------------------------------------
-- Auteur(s)        : Barbara Rivals
--
-- Projet           : UART_AXI
--
-- Date de creation : 24/11/2014
--
-- Description      : modele de la partie emission de l'UART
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
use IEEE.std_logic_1164.all;
use IEEE.std_logic_unsigned.all;
use IEEE.std_logic_arith.all;
use IEEE.math_real.all;

use IEEE.std_logic_textio.all;
use std.textio.all;

library std_developerskit;
use std_developerskit.std_iopak.all;

---------------------------------------------------------------------------
-- DECLARATION DE L'ENTITE
---------------------------------------------------------------------------
entity UART_TX_MODEL_DYNAMIC is
    generic (
        -- Parametres du fichier d'entree
        G_MSG_FILE_NAME         : in string     := "message_in.txt";                    -- Message d'entree (*.txt)
        G_MSG_FILE_FORMAT       : in std_logic  := '1';                                 -- Format du message en entree: '1' = Hexa / '0' = Binary
        -- Parametres de la liaison UART en sortie               
        G_LSB_FIRST             : in std_logic  := '1';                                 -- Ordre de transmission: '1' = LSB first / '0' = MSB first
        G_INTERWORD             : in natural    := 3;                                   -- Intervalle entre 2 mots (en nbre de periode bit UART)
        G_INTERMESSAGE          : in natural    := 30;                                  -- Intervalle entre 2 messages (en nbre de periode bit UART)
        G_BURST_MODE            : in std_logic  := '0'                                  -- Mode burst: '1' = Emission d'un message a chaque IT
    );
   port (
      -- Parametres dynamiques de la liaison UART en sortie                 
      DATA_LENGTH           : in natural    := 8;                                       -- Longueur du message
      PARITY_BIT            : in natural    := 1;                                       -- Bit de parite dans le message (MSB)
      BAUDRATE              : in natural    := 115200;                                  -- Vitesse de transmission (frequence bit)
      STOP_LENGTH           : in natural    := 1;                                       -- Duree du stop bit (en nombre de periode bit UART)
      
      -- Commandes de la liaison UART en sortie
      IT                      : in  std_logic;                                          -- Top de Synchro de generation de message
      UART_TX                 : out std_logic;                                          -- Liaison UART en sortie
      BUSY                    : out std_logic;                                          -- BUSY: '1' = Transfert en cours
      TX_BUFFER               : out std_logic_vector(39 downto 0) := (others => '0')    -- Message lu
   );
end entity UART_TX_MODEL_DYNAMIC;

---------------------------------------------------------------------------
-- DECLARATION DE L'ARCHITECTURE
---------------------------------------------------------------------------
architecture RTL of UART_TX_MODEL_DYNAMIC is

-------------------------------------------------------------------------
-- DECLARATION DES FONCTIONS                                           --
-------------------------------------------------------------------------
procedure Char2QuadBits(
    C       : Character;
    RESULT  : out std_logic_vector(3 downto 0)) is
begin
    case c is
         when '0' => result :=  x"0";
         when '1' => result :=  x"1";
         when '2' => result :=  x"2";
         when '3' => result :=  x"3";
         when '4' => result :=  x"4";
         when '5' => result :=  x"5";
         when '6' => result :=  x"6";
         when '7' => result :=  x"7";
         when '8' => result :=  x"8";
         when '9' => result :=  x"9";
         when 'A' => result :=  x"A";
         when 'B' => result :=  x"B";
         when 'C' => result :=  x"C";
         when 'D' => result :=  x"D";
         when 'E' => result :=  x"E";
         when 'F' => result :=  x"F";
         when 'a' => result :=  x"A";
         when 'b' => result :=  x"B";
         when 'c' => result :=  x"C";
         when 'd' => result :=  x"D";
         when 'e' => result :=  x"E";
         when 'f' => result :=  x"F";
         when others =>
              report "ERROR : Read a '" & c & "', expected a Hex character (0-F)." severity ERROR;
    end case;
end;

---------------------------------------------------------------------------
-- DECLARATION DES SIGNAUX
---------------------------------------------------------------------------
signal clk                      : std_logic := '0';
signal it_q1                    : std_logic := '0';
signal it_q2                    : std_logic := '0';
signal it_pulse                 : std_logic := '0';
signal busy_i                   : std_logic := '0';
signal uart_tx_i                : std_logic := '1';


---------------------------------------------------------------------------
-- DEBUT DU CODE
---------------------------------------------------------------------------
begin

------------------------------------------------------------------------
-- PROCESS : P_CLK_GEN
-- Description : Generation de la clock UART d'emission
------------------------------------------------------------------------
P_CLK_GEN : process
begin
    clk <= '0';
    wait for (1 sec / BAUDRATE)/2;
    clk <= '1';
    wait for (1 sec / BAUDRATE)/2;
end process;

------------------------------------------------------------------------
-- PROCESS : P_IT_DETECT
-- Description : Detection de front du signal d'IT
------------------------------------------------------------------------
P_IT_DETECT : process (clk)
begin
    if Rising_edge(clk) then
        it_q1 <= IT;
        it_q2 <= it_q1;
    end if;
end process;

it_pulse <= it_q1 and not(it_q2);

------------------------------------------------------------------------
-- PROCESS : P_MAIN
-- Description : Boucle principale
------------------------------------------------------------------------
P_MAIN : process
file     Msg_File       : text;
variable Line_in        : line := NULL;
variable Str            : String(1 to 40) := (others => nul);
variable StrLen         : natural := 0;
variable Word_Cnt       : natural := 0;
variable Msg_Cnt        : natural := 0;
variable Tx_Buffer_v      : std_logic_vector(39 downto 0) := (others => '0');
variable EOF            : boolean := false;
variable EOL            : boolean := false;
-- Fonction de recherche d'un caractere
function Find(constant str: string; c : character) return integer is
variable result : integer := 1;
begin
    result := 1;
    while (str(result) /= c and result<str'right) loop
        result := result+1;
    end loop;
    if (str(result) /= C and result=str'right) then
        result := 0;
    end if;

    return result;
end function Find;
begin

    -- Attente d'IT
    wait until (rising_Edge(clk) and it_pulse = '1');
    -- Ouverture du fichier
    FILE_OPEN(Msg_File,G_MSG_FILE_NAME,read_mode);
    report "Opening input message file: " & G_MSG_FILE_NAME;

    ------------------------------------------------------------------------
    -- Boucle de fin de fichier
    ------------------------------------------------------------------------
    EOF_Loop : while (EOF = false) loop

        EOL := false;
        EOF := endfile(Msg_File);
        Word_Cnt := 0;
        Msg_Cnt := Msg_Cnt + 1;
        report "=== Transmission of Message " & To_String(Msg_Cnt) & " ===" severity NOTE;
        busy_i <= '1';

        --------------------------------------------------------------------
        -- Boucle de fin de ligne
        --------------------------------------------------------------------
        EOL_Loop : while (EOL = false) loop

            ----------------------------------------------------------------
            -- Lecture du message
            ----------------------------------------------------------------
            -- Parse de la premiere string
            fscan(Msg_File,Line_In,"%s",Str);

            -- Recherche du caractere de fin de ligne
            StrLen := Find(Str,';');
            if (StrLen /= 0) then
                Str(StrLen) := nul;
                EOL := true;
            else
                StrLen := Find(Str,nul);
            end if;

            if (StrLen = 0) then
              assert false
                report "ERROR : Reading message file" severity ERROR;
            end if;

            Tx_Buffer_v := (others => '0');
            -- Preparation du buffer d'emission
            if (G_MSG_FILE_FORMAT = '1') then   -- Lecture d'un fichier hexa
                for i in 1 to StrLen-1 loop
                    Char2QuadBits(Str(i),Tx_Buffer_v(((StrLen-i)*4)-1 downto ((StrLen-i-1)*4)));
                end loop;
            else                        -- Lecture d'un fichier binaire
                for i in 1 to StrLen-1 loop
                    if (Str(i) /= '0') and (Str(i) /= '1') then
                        report "ERROR : Invalid character in Word " & To_String(Word_Cnt) & ": " & Str severity ERROR;
                    end if;
                    Tx_Buffer_v(StrLen-1-i) := From_String(Str(i to i));
                end loop;
            end if;


            ----------------------------------------------------------------
            -- Envoi du message
            ----------------------------------------------------------------
            Word_Cnt := Word_Cnt + 1;
            report "Transmission of Word " & To_String(Word_Cnt) & " of Message " & To_String(Msg_Cnt) severity NOTE;


            -- Start bit
            uart_tx_i <= '0';
            wait until rising_edge(clk);

            -- Data utiles
            if (G_LSB_FIRST = '1') then             -- LSB en premier
                for i in 0 to DATA_LENGTH-1 loop
                    uart_tx_i <= Tx_Buffer_v(i);
                    wait until rising_edge(clk);
                end loop;
            else                                    -- MSB en premier
                for i in DATA_LENGTH-1 downto 0 loop
                    uart_tx_i <= Tx_Buffer_v(i);
                    wait until rising_edge(clk);
                end loop;
            end if;

            -- Parity bit
            if (PARITY_BIT = 1) then
                uart_tx_i <= Tx_Buffer_v(DATA_LENGTH);
                wait until rising_edge(clk);
            end if;

            -- Stop bit
            for i in 1 to STOP_LENGTH loop
                uart_tx_i <= '1';
                wait until rising_edge(clk);
            end loop;

            -- Gap entre 2 mots
            for i in 1 to G_INTERWORD loop
                wait until rising_edge(clk);
            end loop;
            
            TX_BUFFER   <= Tx_Buffer_v;

        end loop EOL_Loop;


        report "End of transmission of Message " & To_String(Msg_Cnt) severity NOTE;


        -- Mode Burst: Envoi du message suivant a chaque IT
        if (G_BURST_MODE = '1') then
            busy_i <= '0';
            wait until (rising_Edge(clk) and it_pulse = '1');
        else    -- Mode auto: Envoi de tous les messages a la suite
            -- Gap entre 2 messages
            for i in 1 to G_INTERMESSAGE loop
                wait until rising_Edge(clk);
            end loop;
        end if;

    end loop EOF_Loop;

    busy_i <= '0';
    
    -- Fermeture du fichier
    FILE_CLOSE(Msg_File);
    report "Closing input message file: " & G_MSG_FILE_NAME;
    wait;
end process ;

UART_TX     <= uart_tx_i;
BUSY        <= busy_i;


------------------------------------------------------------------------
-- PROCESS : P_BUSY_MONITORING
-- Description : Monitoring du busy
------------------------------------------------------------------------
P_BUSY_MONITORING : process
begin
    wait until (rising_edge(clk) and it_pulse = '1' and busy_i = '1');
    report "ERROR : IT detecte pendant une transmission en cours!" severity ERROR;
end process ;

end RTL;
---------------------------------------------------------------------------
-- END OF FILE
---------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Copyright (c) Elsys Group
--
-- Use of this source code through a simulator and/or a compiler tool
-- is illegal if not authorized through Elsys Group License agreement.
-------------------------------------------------------------------------------
-- File : uart_tx.vhd
-- Author : Stephen Neopane 
-- Email : 
-- Organization: Elsys Cachan
-- Created : 03 May 2023
-- Last update : 03 May 2023
-- Simulators : ModelSim SE 10.5c
-- Synthesizers: QModelSim SE 10.5c
-- Targets :
-- Dependency : None
----------------------------------------------------------------------
-- Description : Description of my package
----------------------------------------------------------------------
-- Version : 1
-- Date : 2023 3rd May 
-- Modifier : Stephen Neopane	
-- Modif. : 
-- Second Line of my modifications : 
---------------------------------------------------------------------

----------------------- Libraries in use ----------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

------------------------ UART TX ENTITY ------------------------------
entity uart_tx is
    port (
         
        Clk     : in  std_logic;
        Rst     : in  std_logic;
        -- AMBA Interface
        Wdata   : in  std_logic_vector(7 downto 0);
        Rdata   : out std_logic_vector(7 downto 0);
        Adress  : in  std_logic_vector(7 downto 0); -- 16
        RW      : in  std_logic;
        Req     : in  std_logic;
        Ack     : out std_logic;
        -- UART Tx Interface
        Tx      : out std_logic;
        Done    : out std_logic;
        IRQ     : out std_logic
    );
end uart_tx;

--------------------------- ARCHITECTURE -----------------------------
architecture ARCH_TX of UART_TX is

    ------------------------- Baudrate calculation ---------------------
    constant BAUDRATE : integer := 115200;                               -- Formula for the baudrate counter (1/baudrate) = 1/115200,Divisor : ((1/16*b) / (1/f))
    constant DIVISOR : integer := integer(50_000_000 / (16 * BAUDRATE)); -- with b= baudrate, f= 50Mhz, & 16 because that is how many cuts whe want in our range (it can change)

    ------------- State machine for UART operation ------------------
    type state is (idle, start, data, parity, stop);

    ------------------------ Memory ------------------------------
    type memory_type is array (0 to 1) of std_logic_vector(7 downto 0);

    -------------------------- Signals  -----------------------------

    --                                                                        We need the counter to count until the Max Value of Divisor,however the divisor starts at 0 so the formula is 
    -- Counter for baudrate generation                                   --   (f/(16*baudrate)) - 1 <=> equvalent of DIVISOR-1
    signal counter : integer range 0 to DIVISOR-1 := 0;                  --  Initialised to 0 
    
    -- State
    signal current_state : state := idle;

    -- Register
    signal memo : memory_type;     -- 0x00 for data | 0x01 for control
    signal reg_ctrl : std_logic_vector(1 downto 0) := "00";              -- reg_ctrl(0) <= 1 for start_bit  reg_ctrl(1) <= 1 for parity bit                  
    signal reg_data : std_logic_vector(7 downto 0) := (others => '0');   -- temporary storage for the 8 bit data that needs to be transmitted over the UART

    -- Data shift
    -- signal data_shift : std_logic_vector(7 downto 0);
    -- signal bit_position : integer range 0 to 7 := 0;


---------------------- ARCHITECTURE BEGIN ----------------------------           
begin

------------------------- AMBA Process -------------------------------
--  
    Ack <= '0'; -- ACK signal starting value
    AMBA : process(Clk, Rst, Req) is 
    begin
        if Rst = '0' then 
           Ack <= '0';
           Rdata <= (others => '0');
        else
            if rising_edge(Clk) then
                       if Req ='1' and RW = '1' then
                          memo(to_integer(unsigned(Adress))) <= Wdata;    -- Writing  
                          Ack <= '1';		
                    elsif Req ='1' and RW = '0' then
                          Rdata <= memo(to_integer(unsigned(Adress))) ;   -- Reading 
                          Ack <= '1';
                    elsif Req = '0' then                                  -- No request
                          Ack <= '0';
                   end if;
            else 
                       if Req = '0' and RW ='0' then 
                          Ack <= '0';
                       end if;		
            end if;
        end if;    
      end process AMBA;    


------------------------- Data Shift Process ----------------------------
--
--    data_shifting : process (Clk, Rst)
--    begin
--       if Rst = '0' then
--            data_shift <= (others => '0');
--            bit_position <= 0;
--        elsif rising_edge(Clk) then
--            if current_state = data then
--                data_shift(bit_position) <= memo(0)(bit_position);
--                bit_position <= bit_position + 1;
--               if bit_position = 7 then
--                   bit_position <= 0;
--               end if;
--          end if;
--      end if;
--  end process data_shifting;
-------------------------------- Parity --------------------------------
parity_calculation : process (Clk, Rst, current_state, reg_data)
variable ones_count : integer range 0 to 8;
begin
    if Rst = '0' then
        reg_ctrl(1) <= '0';
    elsif rising_edge(Clk) then
        if current_state = data then
            ones_count := 0;
            for i in reg_data'range loop
                if reg_data(i) = '1' then
                    ones_count := ones_count + 1;
                end if;
            end loop;
            if ones_count mod 2 = 0 then
                reg_ctrl(1) <= '0';
            else
                reg_ctrl(1) <= '1';
            end if;
        end if;
    end if;
end process parity_calculation;




------------------------- TX signal states -----------------------------    
Tx_signal: process(clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then                            -- Starting values 
                tx <= '1';
                counter <= 0;
                current_state <= idle;
                reg_ctrl <= "00";
            else
                case current_state is
                    when idle =>                         -- Idle state : tx <- 1 unless start bit 
                        if reg_ctrl(0) = '1' then        -- reg_ctrl 0 controls the start bit 
                            tx <= '0';                   -- start bit : tx <= 0
                            counter <= 0;                -- Counter set at 0
                            reg_data <= memo(0);         -- Load from memory
                            current_state <= start;
                        else
                            tx <= '1';                  
                            current_state <= idle;
                        end if;

                    when start =>                       -- Start state 
                        if counter = DIVISOR-1 then     -- if counter = max value then we know we have been through 1 bit 
                            counter <= 0;               -- Restart counter if max value obtained
                            current_state <= data;      -- end of start bit and start of data bits
                        else
                            counter <= counter + 1;     -- Counter counts until max value which is (divisor-1) value
                            current_state <= start;      
                        end if;

                    when data =>
                        if counter = DIVISOR-1 then     -- Data state
                            counter <= 0;
                            if reg_data(0) = '1' then   -- Based on LSB 
                                tx <= '1';
                            else
                                tx <= '0';
                            end if;
                            reg_data <= std_logic_vector(unsigned(reg_data(6 downto 0)) srl 1) & '0'; -- register is shifted right by one position, discarding the LSB and preparing for the next bit transmission.
                            current_state <= parity;
                        else
                            counter <= counter + 1;
                            current_state <= data;
                        end if;

                    when parity =>                      -- Parity State 
                        if counter = DIVISOR-1 then
                            counter <= 0;
                            if reg_ctrl(1) = '1' then   -- Parity Bit 
                                tx <= '0';
                            else
                                tx <= '1';
                            end if;
                            current_state <= stop;      
                        else
                            counter <= counter + 1;
                            current_state <= parity;
                        end if;

                    when stop =>
                        if counter = DIVISOR-1 then     -- Stop state 
                            counter <= 0;
                            tx <= '1';
                            current_state <= idle;      -- Return to idle state so tx <= 1
                            reg_ctrl <= "00";
                            done <= '1';
                            IRQ <= '1';                 
                        else
                            counter <= counter + 1;
                            current_state <= stop;
                            IRQ <= '0';
                        end if;
                end case;
            end if;
        end if;
    end process Tx_signal;

    ------------------------- TX Data transmission ----------------------
    Tx_transmission : process (Clk, Reset)
    begin 
        if Rst = '0' then 
           tx <= '1'; 
        elsif rising_edge(Clk) then
            case current_state is
                when idle => tx <= '1';
                when start => tx <= '0';
                --when data  =>                                   -- if rising.edge(Clk) then
                                                                --      data_shift(bit_position) <= memo(0)(bit_position);
                                                                --      bit_position <= bit_position + 1;
                                                                --      if bit_position = 7 then
                                                                --          bit_position <= 0;
                                                                --      end if;
                                                                --  end if;
                when parity => tx <= parity_bit;            -- UNDEFINED 
                when stop => tx <= '1';
                when others => 'U';
            end case;
        end if;
    end process;

end architecture;


--- ERRORS LOG -----------------------------------------------------------------------
-- Parity Bit 
-- Parity verification and calculation
-- Data shifiting error

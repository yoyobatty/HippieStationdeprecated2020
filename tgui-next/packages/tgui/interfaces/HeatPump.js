import { toFixed } from 'common/math';
import { Fragment } from 'inferno';
import { useBackend } from '../backend';
import { AnimatedNumber, Box, Button, Icon, LabeledList, NumberInput, ProgressBar, Section } from '../components';
import { kelvinToCelsius } from './common/AtmosBits';
import { formatPower } from './common/PowerBits';
import { TemperatureScale } from './ThermoMachine';

// hippie -- the station heat pump (hippiestation/code/modules/atmospherics/
// machinery/heat_pump.dm). It moves heat out of the chilled loop on its input
// into the condenser loop on its output, on its room's power. Shown: what it's
// doing and why, the heat it moves for the power it draws, both loops, and its
// setpoint and power limit.

const statusOf = data => {
  if (!data.on) {
    return ['Off', 'label', 'power-off'];
  }
  if (!data.powered) {
    return ['No power', 'bad', 'plug'];
  }
  if (data.running) {
    return ['Cooling the chilled loop', 'blue', 'snowflake'];
  }
  return ['Idle: the chilled loop is at or under its setpoint', 'good',
    'check'];
};

const LoopTemperature = props => {
  const { temperature, pressure, color } = props;
  return (
    <Box>
      <Box inline fontSize="22px" bold color={color}>
        <AnimatedNumber
          value={temperature}
          format={value => toFixed(value, 1)} /> K
      </Box>
      <Box inline ml={1} color="label">
        {kelvinToCelsius(temperature)} °C · {toFixed(pressure, 0)} kPa
      </Box>
    </Box>
  );
};

export const HeatPump = props => {
  const { act, data } = useBackend(props);
  const [status, statusColor, statusIcon] = statusOf(data);
  return (
    <Fragment>
      <Section
        title="Station heat pump"
        buttons={(
          <Button
            icon="power-off"
            color={data.on ? 'good' : 'default'}
            content={data.on ? 'On' : 'Off'}
            onClick={() => act('power')} />
        )}>
        <Box mb={1} color={statusColor}>
          <Icon name={statusIcon} mr={1} />
          {status}
        </Box>
        <LabeledList>
          <LabeledList.Item label="Heat moved">
            <AnimatedNumber value={data.heat_moved} format={formatPower} />
          </LabeledList.Item>
          <LabeledList.Item label="Power drawn">
            <ProgressBar
              value={data.power}
              minValue={0}
              maxValue={Math.max(1, data.max_power)}
              color={data.running ? 'average' : 'default'}>
              {formatPower(data.power)} of {formatPower(data.max_power)}
            </ProgressBar>
          </LabeledList.Item>
          <LabeledList.Item label="COP">
            {data.running ? toFixed(data.cop, 2) : '—'}
          </LabeledList.Item>
        </LabeledList>
      </Section>
      <Section title="Chilled loop (input)">
        <LoopTemperature
          temperature={data.cold}
          pressure={data.cold_pressure}
          color="blue" />
        <TemperatureScale
          value={data.cold}
          target={data.setpoint}
          min={data.setpoint_min}
          max={data.setpoint_max} />
      </Section>
      <Section title="Condenser loop (output)">
        <LoopTemperature
          temperature={data.hot}
          pressure={data.hot_pressure}
          color="orange" />
      </Section>
      <Section title="Setpoint">
        <Box>
          <Button
            icon="minus"
            disabled={data.setpoint <= data.setpoint_min}
            onClick={() => act('setpoint', { adjust: -10 })} />
          <NumberInput
            width="80px"
            unit="K"
            value={Math.round(data.setpoint)}
            minValue={Math.round(data.setpoint_min)}
            maxValue={Math.round(data.setpoint_max)}
            step={5}
            stepPixelSize={3}
            onChange={(e, value) => act('setpoint', { target: value })} />
          <Button
            icon="plus"
            disabled={data.setpoint >= data.setpoint_max}
            onClick={() => act('setpoint', { adjust: 10 })} />
          <Box inline ml={1} color="label">
            {kelvinToCelsius(data.setpoint)} °C · cools the chilled loop
            no further
          </Box>
        </Box>
      </Section>
      <Section title="Power limit">
        <Button
          icon="minus"
          disabled={data.max_power <= 0}
          onClick={() => act('max_power', { adjust: -10000 })} />
        <NumberInput
          width="80px"
          unit="kW"
          value={Math.round(data.max_power / 1000)}
          minValue={0}
          maxValue={Math.round(data.max_power_cap / 1000)}
          step={5}
          stepPixelSize={3}
          onChange={(e, value) => act('max_power', { target: value * 1000 })} />
        <Button
          icon="plus"
          disabled={data.max_power >= data.max_power_cap}
          onClick={() => act('max_power', { adjust: 10000 })} />
      </Section>
    </Fragment>
  );
};

/*
 * Lenovo 300e 2nd Gen (AMD, product 82GK): makes the trackpad appear.
 *
 * The laptop's firmware asks its embedded controller which trackpad is fitted
 * before saying where it is. Linux asks too early in boot, gets no answer, and
 * is told the trackpad has no address, so no driver is ever attached to it.
 *
 * This adds a second description of the same trackpad with the address written
 * down: I2C bus D, address 0x15, interrupt on GPIO 9, as the firmware itself
 * reports once the controller is awake. It contains no memory addresses, so it
 * does not depend on the BIOS version. Build with: iasl touchpad.dsl
 */
DefinitionBlock ("", "SSDT", 2, "KIOSK", "TPAD82GK", 0x00000001)
{
    External (\_SB.I2CD, DeviceObj)
    External (\_SB.GPIO, DeviceObj)

    Scope (\_SB.I2CD)
    {
        Device (KTPD)
        {
            Name (_HID, "PNP0C50")
            Name (_UID, One)
            Name (_CRS, ResourceTemplate ()
            {
                I2cSerialBusV2 (0x0015, ControllerInitiated, 0x00061A80,
                    AddressingMode7Bit, "\\_SB.I2CD", 0x00, ResourceConsumer, , Exclusive, )
                GpioInt (Level, ActiveLow, Exclusive, PullUp, 0x0000,
                    "\\_SB.GPIO", 0x00, ResourceConsumer, , ) { 0x0009 }
            })

            Method (_STA, 0, NotSerialized) { Return (0x0F) }

            Method (_DSM, 4, Serialized)
            {
                If ((Arg0 == ToUUID ("3cdff6f7-4267-4555-ad05-b30a3d8938de")))
                {
                    If ((ToInteger (Arg2) == Zero)) { Return (Buffer (One) { 0x03 }) }
                    If ((ToInteger (Arg2) == One)) { Return (One) }
                }
                Return (Buffer (One) { 0x00 })
            }
        }
    }
}
